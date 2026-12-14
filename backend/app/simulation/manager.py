"""Local authenticated worker manager with durable, single-run capacity."""

import argparse
import hmac
import json
import re
import secrets
import sqlite3
import time
from contextlib import closing
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from uuid import UUID

from pydantic import BaseModel, ConfigDict, UUID4, ValidationError

from app.schemas.admin import FixtureProfile, ScenarioName
from app.simulation.evidence import EvidenceArchive
from app.simulation.provider import (
    RESULT, ProvisioningFailed, manager_port, read_manager_token, sign_message,
)
from app.simulation.runner import Fixture, SimulationFailed


class RunRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    run_id: UUID4
    scenario: ScenarioName
    fixture: FixtureProfile


class DuplicateRun(RuntimeError):
    pass


class CapacityUnavailable(RuntimeError):
    pass


class RunLedger:
    def __init__(self, path: Path):
        self.path = path
        with closing(self._connect()) as db, db:
            db.execute("""
                CREATE TABLE IF NOT EXISTS runs (
                    id TEXT PRIMARY KEY, owner TEXT NOT NULL, scenario TEXT NOT NULL,
                    fixture TEXT NOT NULL, started_at TEXT NOT NULL, state TEXT NOT NULL,
                    evidence TEXT, released INTEGER NOT NULL DEFAULT 0
                )
            """)
            db.execute("""
                CREATE TABLE IF NOT EXISTS resources (
                    run_id TEXT NOT NULL REFERENCES runs(id), role TEXT NOT NULL,
                    container_id TEXT NOT NULL UNIQUE, PRIMARY KEY (run_id, role)
                )
            """)
            db.execute("CREATE TABLE IF NOT EXISTS request_nonces (nonce TEXT PRIMARY KEY)")

    def consume_nonce(self, nonce: str) -> bool:
        with closing(self._connect()) as db, db:
            return db.execute(
                "INSERT OR IGNORE INTO request_nonces VALUES (?)", (nonce,)
            ).rowcount == 1

    def _connect(self):
        db = sqlite3.connect(self.path, timeout=5)
        db.execute("PRAGMA foreign_keys=ON")
        return db

    def reserve(self, request: RunRequest) -> str:
        owner = secrets.token_hex(16)
        with closing(self._connect()) as db, db:
            db.execute("BEGIN IMMEDIATE")
            if db.execute("SELECT 1 FROM runs WHERE id=?", (str(request.run_id),)).fetchone():
                raise DuplicateRun
            if db.execute("SELECT 1 FROM runs WHERE released=0").fetchone():
                raise CapacityUnavailable
            db.execute(
                "INSERT INTO runs (id, owner, scenario, fixture, started_at, state) "
                "VALUES (?, ?, ?, ?, ?, 'preparing')",
                (str(request.run_id), owner, request.scenario, request.fixture,
                 datetime.now(timezone.utc).isoformat()),
            )
        return owner

    def available(self) -> bool:
        with closing(self._connect()) as db:
            return db.execute("SELECT 1 FROM runs WHERE released=0").fetchone() is None

    def resource(self, run_id: UUID, role: str, container_id: str) -> None:
        with closing(self._connect()) as db, db:
            db.execute("INSERT INTO resources VALUES (?, ?, ?)", (str(run_id), role, container_id))

    def resources(self, run_id: UUID) -> dict[str, str]:
        with closing(self._connect()) as db:
            return dict(db.execute(
                "SELECT role, container_id FROM resources WHERE run_id=?", (str(run_id),)
            ))

    def state(self, run_id: UUID, state: str, evidence: dict | None = None) -> None:
        with closing(self._connect()) as db, db:
            db.execute("UPDATE runs SET state=?, evidence=? WHERE id=?", (
                state, json.dumps(evidence) if evidence is not None else None, str(run_id),
            ))

    def release(self, run_id: UUID) -> None:
        with closing(self._connect()) as db, db:
            db.execute(
                "UPDATE runs SET released=1 WHERE id=? AND state='completed'"
                " AND json_extract(evidence, '$.cleanup_sha256') IS NOT NULL", (str(run_id),),
            )


class WorkerManager:
    def __init__(self, ledger: RunLedger, provisioner, archive: EvidenceArchive):
        self.ledger = ledger
        self.provisioner = provisioner
        self.archive = archive

    def execute(self, request: RunRequest) -> dict:
        owner = self.ledger.reserve(request)
        reply = {"run_id": str(request.run_id)}
        started_at = datetime.now(timezone.utc).isoformat()
        try:
            self.archive.begin(request.run_id)
        except Exception:
            self.ledger.state(request.run_id, "evidence_failed", {"error": "evidence_unavailable"})
            return {**reply, "state": "unknown"}
        try:
            fixture = self.provisioner.prepare(request, owner, self.ledger)
            self.ledger.state(request.run_id, "running")
            result = self.provisioner.run(fixture, request.scenario, Fixture[request.fixture.upper()])
            reply.update(state="completed", result=RESULT.dump_python(
                RESULT.validate_python(result), mode="json"
            ))
        except ProvisioningFailed:
            reply.update(state="failed", attempted_events=0, confirmed_events=0)
        except SimulationFailed as exc:
            reply.update(state="failed", attempted_events=exc.attempted_events,
                         confirmed_events=exc.confirmed_events)
        except Exception:
            # CLI timeout, failed handoff or lost output can leave a live worker.
            reply.update(state="unknown")

        resources = self.ledger.resources(request.run_id)
        try:
            details = self.provisioner.evidence(request.run_id, owner, resources)
            archived_outcome = reply
            if reply["state"] == "completed":
                inventory = details["inventory"]
                complete_inventory = (
                    set(inventory) == {"postgres", "redis", "worker"}
                    and set(inventory) == set(resources)
                    and all(item["id"] == resources[role]
                            and item["status"] in ("running", "exited", "created")
                            for role, item in inventory.items())
                )
                phases = {record["phase"]: record["exit_code"] for record in details["phases"]}
                if not complete_inventory or any(
                    phases.get(phase) != 0 for phase in ("migration", "seed", "runner")
                ):
                    raise ValueError("Worker evidence is incomplete.")
                raw = reply["result"]
                archived_outcome = {**reply, "result": {
                    **{side: {key: raw[side][key] for key in (
                        "line_id", "category", "current_score", "baseline_score", "ratio",
                        "window", "calculated_at",
                    )} for side in ("before", "after")},
                    "events": raw["events"], "duplicate": raw["duplicate"],
                }}
            evidence = {
                "request": request.model_dump(mode="json"), "started_at": started_at,
                "finished_at": datetime.now(timezone.utc).isoformat(), "outcome": archived_outcome,
                **details,
            }
            before_sha = self.archive.write(request.run_id, "before-cleanup.json", evidence)
            self.archive.verify(request.run_id, "before-cleanup.json", before_sha)
            refs = {"before_cleanup_sha256": before_sha}
            self.ledger.state(request.run_id, reply["state"], refs)
        except Exception:
            self.ledger.state(request.run_id, "evidence_failed", {"error": "evidence_unavailable"})
            return {"run_id": str(request.run_id), "state": "unknown"}

        cleanup = {"status": "retained", "remaining": resources}
        if reply["state"] == "completed":
            try:
                self.provisioner.cleanup(request.run_id, owner, resources)
                cleanup = {"status": "removed", "remaining": {}}
            except Exception:
                cleanup = {
                    "status": "operator_review_required",
                    "remaining": getattr(self.provisioner, "cleanup_remaining", resources),
                }
        try:
            cleanup_sha = self.archive.write(request.run_id, "cleanup.json", cleanup)
            self.archive.verify(request.run_id, "cleanup.json", cleanup_sha)
            refs["cleanup_sha256"] = cleanup_sha
            state = "cleanup_failed" if cleanup["status"] == "operator_review_required" else reply["state"]
            self.ledger.state(request.run_id, state, refs)
        except Exception:
            self.ledger.state(request.run_id, "evidence_failed", refs)
            return {"run_id": str(request.run_id), "state": "unknown"}
        if cleanup["status"] == "removed":
            self.ledger.release(request.run_id)
        elif cleanup["status"] == "operator_review_required":
            return {"run_id": str(request.run_id), "state": "unknown"}
        return reply


def make_server(port: int, token: str, manager: WorkerManager) -> ThreadingHTTPServer:
    class Handler(BaseHTTPRequestHandler):
        timeout = 5
        _nonce = None

        def log_message(self, *_args):
            # Do not log request lines, headers or exception details.
            return

        def _reply(self, status: int, payload: dict):
            body = json.dumps(payload, separators=(",", ":")).encode()
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(body)))
            if self._nonce is not None:
                self.send_header("X-Simulation-Signature", sign_message(
                    token, "response", self._nonce, str(status), body
                ))
            self.end_headers()
            self.wfile.write(body)

        def _authorized(self, body: bytes = b"") -> bool:
            values = self.headers.get_all("Authorization") or []
            nonces = self.headers.get_all("X-Simulation-Nonce") or []
            if (
                len(values) == len(nonces) == 1
                and re.fullmatch(r"[0-9]{10}\.[a-f0-9]{32}", nonces[0])
                and abs(int(time.time()) - int(nonces[0].split(".", 1)[0])) <= 60
            ):
                context = f"{self.command} {self.path}"
                if context.isascii():
                    signature = sign_message(token, "request", nonces[0], context, body)
                    if hmac.compare_digest(values[0].encode("utf-8"), f"HMAC {signature}".encode()):
                        self._nonce = nonces[0]
                        return True
            self._reply(401, {"error": "unauthorized"})
            return False

        def do_GET(self):
            if not self._authorized():
                return
            if self.path != "/ready":
                return self._reply(404, {"error": "not_found"})
            try:
                ready = manager.ledger.available() and manager.provisioner.ready()
            except Exception:
                ready = False
            self._reply(200 if ready else 503, {"ready": ready})

        def do_POST(self):
            if self.path != "/runs":
                return self._reply(404, {"error": "not_found"})
            try:
                lengths = self.headers.get_all("Content-Length") or []
                if self.headers.get("Transfer-Encoding") or len(lengths) != 1:
                    raise ValueError
                size = int(lengths[0])
                if not 0 < size <= 1024:
                    raise ValueError
                body = self.rfile.read(size)
                if len(body) != size:
                    raise ValueError
            except (ValueError, OSError):
                return self._reply(400, {"error": "invalid_request"})
            if not self._authorized(body):
                return
            try:
                request = RunRequest.model_validate_json(body)
            except ValidationError:
                return self._reply(400, {"error": "invalid_request"})
            try:
                if not manager.ledger.consume_nonce(self._nonce):
                    return self._reply(409, {"error": "replayed_request"})
                reply = manager.execute(request)
            except DuplicateRun:
                return self._reply(409, {"error": "duplicate_run"})
            except CapacityUnavailable:
                return self._reply(429, {"error": "capacity_unavailable"})
            except Exception:
                # An exception may follow dispatch. Do not signal safe redispatch.
                return self._reply(500, {"error": "outcome_unknown"})
            self._reply(200, reply)

    server = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    server.daemon_threads = False
    return server


def main() -> None:
    from app.simulation.docker_worker import DockerProvisioner

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", default="8765", type=manager_port)
    parser.add_argument("--token-file", required=True, type=Path)
    parser.add_argument("--ledger", required=True, type=Path)
    parser.add_argument("--evidence-dir", required=True, type=Path)
    parser.add_argument("--docker", required=True, type=Path)
    parser.add_argument("--snapshot", required=True, type=Path)
    parser.add_argument("--manifest", required=True, type=Path)
    parser.add_argument("--postgres-image", required=True)
    parser.add_argument("--redis-image", required=True)
    parser.add_argument("--runner-image", required=True)
    args = parser.parse_args()
    try:
        token = read_manager_token(args.token_file)
        provisioner = DockerProvisioner(
            args.docker, args.snapshot, args.manifest,
            args.postgres_image, args.redis_image, args.runner_image,
        )
        archive = EvidenceArchive(args.evidence_dir, Path(__file__).resolve().parents[3])
        manager = WorkerManager(RunLedger(args.ledger), provisioner, archive)
        server = make_server(args.port, token, manager)
    except Exception:
        parser.exit(1, "Simulation manager configuration or startup failed.\n")
    with server:
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()
