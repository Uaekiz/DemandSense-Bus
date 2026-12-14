"""Worker-manager unit tests with no Docker, PostgreSQL or Redis connections."""

import hashlib
import io
import json
import subprocess
import sys
import time
from datetime import datetime, timezone
from email.message import Message
from pathlib import Path
from types import SimpleNamespace
from uuid import uuid4

import pytest
from pydantic import ValidationError

from app.schemas.demand import DemandResponse, DemandWindow
from app.schemas.event import EventResponse
from app.services.admin import AdminSimulationService, SimulationWorkerUnavailable
from app.simulation import manager, provider
from app.simulation.docker_worker import DockerProvisioner
from app.simulation import evidence, worker_entry
from app.simulation.manager import (
    CapacityUnavailable, DuplicateRun, RunLedger, RunRequest, WorkerManager,
)
from app.simulation.provider import LocalSimulationProvider, ProvisioningFailed, WorkerOutcomeUnknown
from app.simulation.runner import Fixture, SimulationFailed, SimulationResult
from app.simulation.isolation import SimulationTarget

NOW = datetime(2026, 12, 13, 9, tzinfo=timezone.utc)


def _result():
    def demand(score, ratio, category):
        return DemandResponse(
            line_id=1, current_score=score, baseline_score=10, ratio=ratio,
            category=category, label=category, disclaimer="test",
            window=DemandWindow(start=NOW, end=NOW), calculated_at=NOW,
        )
    return SimulationResult(
        demand(0, 0, "QUIETER"), demand(7, .7, "QUIETER"),
        tuple(EventResponse(event_id=i, status="ACCEPTED", points=1, server_timestamp=NOW)
              for i in range(7)),
        EventResponse(event_id=None, status="SUPPRESSED_COOLDOWN", points=0, server_timestamp=NOW),
    )


def _request():
    return RunRequest(run_id=uuid4(), scenario="quieter", fixture="markdown")


class FakeProvisioner:
    def __init__(self):
        self.calls = []
        self.fail_prepare = self.fail_run = self.fail_cleanup = None
        self.ledger = None

    def prepare(self, request, owner, ledger):
        self.ledger = ledger
        self.calls.append(("prepare", request.run_id, owner))
        ledger.resource(request.run_id, "postgres", request.run_id.hex * 2)
        if self.fail_prepare:
            raise self.fail_prepare
        ledger.resource(request.run_id, "redis", "e" + request.run_id.hex + "e" * 31)
        ledger.resource(request.run_id, "worker", "f" + request.run_id.hex + "f" * 31)
        return request.run_id

    def evidence(self, run_id, owner, resources):
        return {
            "inventory": {role: {"id": cid, "status": "running"} for role, cid in resources.items()},
            "source_sha256": {},
            "phases": [evidence.phase_record(phase, 0) for phase in ("migration", "seed", "runner")],
        }

    def run(self, fixture, scenario, profile):
        self.calls.append(("run", fixture, scenario, profile))
        if self.fail_run:
            raise self.fail_run
        return _result()

    def cleanup(self, run_id, owner, resources):
        with self.ledger._connect() as db:
            evidence = db.execute("SELECT evidence FROM runs WHERE id=?", (str(run_id),)).fetchone()
        archived = self.ledger.path.parent / "evidence" / str(run_id) / "before-cleanup.json"
        assert json.loads(evidence[0])["before_cleanup_sha256"] == hashlib.sha256(archived.read_bytes()).hexdigest()
        self.calls.append(("cleanup", run_id, resources))
        if self.fail_cleanup:
            raise self.fail_cleanup


@pytest.fixture(autouse=True)
def private_archive_for_unit_tests(monkeypatch):
    # Windows account ACL policy is an operator precondition, not a unit test dependency.
    monkeypatch.setattr(evidence, "_private", lambda _: None)


def _manager(ledger, fake):
    root = ledger.path.parent / "evidence"
    root.mkdir(exist_ok=True)
    return WorkerManager(ledger, fake, evidence.EvidenceArchive(root.resolve(), Path.cwd()))


def test_missing_or_bad_provider_config(tmp_path, monkeypatch):
    monkeypatch.delenv("SIMULATION_MANAGER_PORT", raising=False)
    monkeypatch.delenv("SIMULATION_MANAGER_TOKEN_FILE", raising=False)
    assert LocalSimulationProvider.from_environment() is None
    token_file = tmp_path / "token"
    token_file.write_text("wrong format")
    monkeypatch.setenv("SIMULATION_MANAGER_PORT", "8765")
    monkeypatch.setenv("SIMULATION_MANAGER_TOKEN_FILE", str(token_file))
    assert LocalSimulationProvider.from_environment() is None
    token_file.write_text("b" * 64)
    assert LocalSimulationProvider.from_environment().port == 8765


@pytest.mark.parametrize("invalid", [{"run_id": "bad"}, {"scenario": "unknown"}, {"image": "forbidden"}])
def test_run_request_validation(invalid):
    with pytest.raises(ValidationError):
        RunRequest.model_validate({**_request().model_dump(), **invalid})


def test_fixture_is_new_and_duplicate_survives_restart(tmp_path):
    path = tmp_path / "runs.sqlite"
    ledger = RunLedger(path)
    fake = FakeProvisioner()
    request = _request()
    reply = _manager(ledger, fake).execute(request)
    assert reply["state"] == "completed"
    assert fake.calls[1] == ("run", request.run_id, "quieter", Fixture.MARKDOWN)
    assert fake.calls[2] == ("cleanup", request.run_id, ledger.resources(request.run_id))
    assert ledger.available()
    restarted = _manager(RunLedger(path), fake)
    with pytest.raises(DuplicateRun):
        restarted.execute(request)
    # A different fixture receives a different ownership token and run ID.
    second = _request()
    restarted.execute(second)
    assert fake.calls[0][1:] != fake.calls[3][1:]


def test_atomic_capacity_across_independent_connections(tmp_path):
    from concurrent.futures import ThreadPoolExecutor
    from threading import Barrier

    path = tmp_path / "runs.sqlite"
    ledgers = [RunLedger(path), RunLedger(path)]
    barrier = Barrier(2)

    def reserve(ledger):
        barrier.wait(timeout=3)
        try:
            ledger.reserve(_request())
            return True
        except CapacityUnavailable:
            return False

    with ThreadPoolExecutor(2) as pool:
        assert sorted(pool.map(reserve, ledgers)) == [False, True]
    assert not RunLedger(path).available()


def test_atomic_capacity_across_processes(tmp_path):
    path = tmp_path / "runs.sqlite"
    RunLedger(path)
    code = """
from pathlib import Path
from uuid import uuid4
import sys
from app.simulation.manager import CapacityUnavailable, RunLedger, RunRequest
try:
    RunLedger(Path(sys.argv[1])).reserve(
        RunRequest(run_id=uuid4(), scenario="normal", fixture="pdf")
    )
except CapacityUnavailable:
    raise SystemExit(7)
"""
    children = []
    try:
        for _ in range(2):
            children.append(subprocess.Popen(
                [sys.executable, "-B", "-c", code, str(path)],
                stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
            ))
        for child in children:
            _, stderr = child.communicate(timeout=15)
            assert not stderr, stderr.decode(errors="replace")
        assert sorted(child.returncode for child in children) == [0, 7]
    finally:
        for child in children:
            if child.poll() is None:
                child.kill()
                child.communicate()


@pytest.mark.parametrize("phase", ["prepare", "run"])
def test_timeout_holds_capacity_and_never_cleans(tmp_path, phase):
    path = tmp_path / "runs.sqlite"
    ledger = RunLedger(path)
    fake = FakeProvisioner()
    setattr(fake, "fail_" + phase, subprocess.TimeoutExpired(["private", "credential"], 1))
    request = _request()
    reply = _manager(ledger, fake).execute(request)
    assert reply == {"run_id": str(request.run_id), "state": "unknown"}
    assert ledger.resources(request.run_id)["postgres"] == request.run_id.hex * 2
    assert len(ledger.resources(request.run_id)) == (1 if phase == "prepare" else 3)
    assert all(call[0] != "cleanup" for call in fake.calls)
    restarted = _manager(RunLedger(path), fake)
    with pytest.raises(DuplicateRun):
        restarted.execute(request)
    with pytest.raises(CapacityUnavailable):
        restarted.execute(_request())


def test_known_provisioning_failure_tracks_partial_resources(tmp_path):
    ledger = RunLedger(tmp_path / "runs.sqlite")
    fake = FakeProvisioner()
    fake.fail_prepare = ProvisioningFailed("private credentials")
    request = _request()
    reply = _manager(ledger, fake).execute(request)
    assert reply["state"] == "failed"
    assert reply["attempted_events"] == reply["confirmed_events"] == 0
    assert all(call[0] != "cleanup" for call in fake.calls)
    assert ledger.resources(request.run_id) == {"postgres": request.run_id.hex * 2}
    assert "private" not in str(reply)
    assert not ledger.available()


def test_cleanup_failure_keeps_capacity_after_result_saved(tmp_path):
    ledger = RunLedger(tmp_path / "runs.sqlite")
    fake = FakeProvisioner()
    fake.fail_cleanup = RuntimeError("private")
    request = _request()
    assert _manager(ledger, fake).execute(request)["state"] == "unknown"
    path = tmp_path / "evidence" / str(request.run_id) / "cleanup.json"
    archived = json.loads(path.read_text())
    assert archived["status"] == "operator_review_required"
    assert archived["remaining"] == ledger.resources(request.run_id)
    assert "private" not in path.read_text()
    assert not ledger.available()


def test_partial_results_preserve_counts_only(tmp_path):
    fake = FakeProvisioner()
    fake.fail_run = SimulationFailed("private", 2, 1, "fixture credential")
    reply = _manager(RunLedger(tmp_path / "runs.sqlite"), fake).execute(_request())
    assert (reply["state"], reply["attempted_events"], reply["confirmed_events"]) == ("failed", 2, 1)
    assert "private" not in str(reply)
    assert "credential" not in str(reply)


def test_transport_auth_and_service_conversion(tmp_path, monkeypatch):
    token = "a" * 64
    real_manager = _manager(RunLedger(tmp_path / "runs.sqlite"), FakeProvisioner())

    class Connection:
        def __init__(self, host, port, timeout):
            assert host == "127.0.0.1" and port == 8765 and timeout > 0

        def connect(self):
            pass

        def request(self, method, path, body, headers):
            nonce = headers["X-Simulation-Nonce"]
            assert token not in str(headers)
            signature = provider.sign_message(token, "request", nonce, f"{method} {path}", body)
            assert headers["Authorization"] == "HMAC " + signature
            reply = real_manager.execute(RunRequest.model_validate_json(body))
            self.body = json.dumps(reply).encode()
            self.signature = provider.sign_message(token, "response", nonce, "200", self.body)

        def getresponse(self):
            return SimpleNamespace(
                status=200, read=lambda _limit: self.body, getheader=lambda *_: self.signature,
            )

        def close(self):
            pass

    monkeypatch.setattr(provider.http.client, "HTTPConnection", Connection)
    response = AdminSimulationService(LocalSimulationProvider(8765, token)).run(
        {"scenario": "quieter", "fixture": "markdown"}
    )
    assert response.active_participant_count == 7 and response.after.ratio == .7


@pytest.mark.parametrize("mode", ["before", "after", "forged"])
def test_transport_failure_never_retries(monkeypatch, mode):
    calls = []

    class Connection:
        def __init__(self, *_args, **_kwargs):
            pass

        def connect(self):
            calls.append("connect")
            if mode == "before":
                raise OSError("private host")

        def request(self, *_args, **_kwargs):
            calls.append("dispatch")
            if mode == "after":
                raise OSError("private credential")

        def getresponse(self):
            return SimpleNamespace(status=200, read=lambda _: b'{}', getheader=lambda *_: "forged")

        def close(self):
            pass

    monkeypatch.setattr(provider.http.client, "HTTPConnection", Connection)
    error_type = SimulationWorkerUnavailable if mode == "before" else WorkerOutcomeUnknown
    with pytest.raises(error_type) as exc:
        LocalSimulationProvider(8765, "a" * 64).execute(
            run_id=uuid4(), scenario="quieter", fixture=Fixture.MARKDOWN
        )
    assert calls.count("dispatch") == (0 if mode == "before" else 1)
    assert "private" not in str(exc.value)


def test_manager_rejects_unauthenticated_and_invalid_requests(monkeypatch):
    manager_calls = []
    monkeypatch.setattr(manager, "ThreadingHTTPServer", lambda address, handler: handler)
    token = "d" * 64
    handler_class = manager.make_server(8765, token, SimpleNamespace(execute=manager_calls.append))

    def post(body, authenticated):
        handler = object.__new__(handler_class)
        handler.command, handler.path = "POST", "/runs"
        handler.headers, handler.rfile = Message(), io.BytesIO(body)
        handler.headers["Content-Length"] = str(len(body))
        if authenticated:
            nonce = f"{int(time.time())}." + "3" * 32
            handler.headers["X-Simulation-Nonce"] = nonce
            sig = provider.sign_message(token, "request", nonce, "POST /runs", body)
            handler.headers["Authorization"] = f"HMAC {sig}"
        replies = []
        handler._reply = lambda status, body: replies.append((status, body))
        handler.do_POST()
        return replies[0]

    assert post(_request().model_dump_json().encode(), False)[0] == 401
    assert post(b'{"run_id":"invalid","scenario":"quieter","fixture":"pdf"}', True)[0] == 400
    assert manager_calls == []


def test_signed_request_replay_after_capacity_rejection_and_restart(tmp_path, monkeypatch):
    path = tmp_path / "runs.sqlite"
    ledger = RunLedger(path)
    blocker = _request()
    ledger.reserve(blocker)
    token = "d" * 64
    body = _request().model_dump_json().encode()
    nonce = f"{int(time.time())}." + "3" * 32
    monkeypatch.setattr(manager, "ThreadingHTTPServer", lambda address, handler: handler)

    def post(ledger, signed_nonce):
        handler_class = manager.make_server(8765, token, _manager(ledger, FakeProvisioner()))
        handler = object.__new__(handler_class)
        handler.command, handler.path = "POST", "/runs"
        handler.headers, handler.rfile = Message(), io.BytesIO(body)
        handler.headers["Content-Length"] = str(len(body))
        handler.headers["X-Simulation-Nonce"] = signed_nonce
        handler.headers["Authorization"] = "HMAC " + provider.sign_message(
            token, "request", signed_nonce, "POST /runs", body
        )
        replies = []
        handler._reply = lambda status, body: replies.append((status, body))
        handler.do_POST()
        return replies[0]

    assert post(ledger, nonce)[0] == 429
    ledger.state(blocker.run_id, "completed", {"cleanup_sha256": "test-fixture"})
    ledger.release(blocker.run_id)
    assert post(RunLedger(path), nonce) == (409, {"error": "replayed_request"})
    assert post(RunLedger(path), f"{int(time.time()) - 61}." + "4" * 32)[0] == 401
    assert ledger.available()


def test_cleanup_excludes_development_and_checks_all_before_removal(monkeypatch):
    provisioner = object.__new__(DockerProvisioner)
    run_id, owner = uuid4(), "private-owner"
    redis, worker, development = "a" * 64, "b" * 64, "c" * 64
    known = {
        redis: {"Config": {"Labels": provisioner._labels(run_id, owner, "redis")}},
        worker: {"Config": {"Labels": provisioner._labels(run_id, owner, "worker")}},
        development: {"Config": {"Labels": {"com.docker.compose.project": "demandsense-bus"}}},
    }
    for data in known.values():
        data["State"] = {"Status": "exited", "Running": False}
    removed = []
    monkeypatch.setattr(provisioner, "_inspect", lambda cid, deadline: known[cid])
    monkeypatch.setattr(provisioner, "_docker", lambda args, deadline: removed.append(args))
    with pytest.raises(RuntimeError, match="outside this run"):
        provisioner.cleanup(run_id, owner, {"redis": redis, "postgres": development})
    assert removed == []
    provisioner.cleanup(run_id, owner, {"redis": redis, "worker": worker})
    assert removed == [["rm", worker], ["rm", redis]]


def test_snapshot_rejects_modified_files_and_env(tmp_path):
    provisioner = object.__new__(DockerProvisioner)
    provisioner.snapshot = tmp_path
    names = ("app/simulation/worker_entry.py", "alembic.ini")
    for name in names:
        path = tmp_path / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(b"example")
    provisioner.manifest = {name: hashlib.sha256(b"example").hexdigest() for name in names}
    provisioner._verify_snapshot()
    (tmp_path / names[0]).write_bytes(b"changed")
    with pytest.raises(ProvisioningFailed, match="manifest"):
        provisioner._verify_snapshot()
    (tmp_path / ".env").write_bytes(b"example")
    with pytest.raises(ProvisioningFailed, match="unsafe"):
        provisioner._verify_snapshot()


def test_provisioning_plan_uses_private_services_and_worker_mount(tmp_path, monkeypatch):
    provisioner = object.__new__(DockerProvisioner)
    provisioner.snapshot = tmp_path
    provisioner.images = tuple("sha256:" + letter * 64 for letter in "abc")
    ledger = RunLedger(tmp_path / "runs.sqlite")
    request = RunRequest(run_id=uuid4(), scenario="busier", fixture="pdf")
    owner = ledger.reserve(request)
    args_seen = []
    identities = iter(letter * 64 for letter in "abc")

    def fake_docker(args, _deadline, **kwargs):
        args_seen.append((args, kwargs))
        if args[0] == "create":
            return next(identities)
        if args[0] == "exec" and "system_identifier" in (kwargs.get("payload") or ""):
            return "12345\n"
        if args[0] == "exec" and "INFO server" in args[-1]:
            return "run_id:" + "d" * 40
        if args[-1] == "prepare":
            return '{"state":"prepared"}'
        return ""

    monkeypatch.setattr(provisioner, "_docker", fake_docker)
    monkeypatch.setattr(provisioner, "_verify_snapshot", lambda: None)
    monkeypatch.setattr(provisioner, "_verify_container", lambda *_: None)
    fixture = provisioner.prepare(request, owner, ledger)
    postgres, redis, worker = [args for args, _ in args_seen if args[0] == "create"]
    assert postgres[postgres.index("--network") + 1] == "none"
    for container in (redis, worker):
        assert container[container.index("--network") + 1] == "container:" + "a" * 64
    for container in (postgres, redis, worker):
        assert "--publish" not in container and "--privileged" not in container
        assert "--memory" in container and "--pids-limit" in container
        assert "--pull" in container and container[container.index("--pull") + 1] == "never"
    assert worker[worker.index("--mount") + 1].endswith(",target=/work,readonly")
    assert "--cap-drop" in worker and "--read-only" in worker
    assert "--init" in worker and "--init" not in postgres and "--init" not in redis
    assert worker[worker.index("--cap-drop") + 1] == "ALL"
    assert worker[worker.index("--security-opt") + 1] == "no-new-privileges"
    assert worker[worker.index("--user") + 1] == "65534:65534"
    assert worker[worker.index("--entrypoint") + 1] == "sleep" and worker[-1] == "infinity"
    assert "--mount" not in postgres and "--mount" not in redis
    assert ledger.resources(request.run_id) == {
        "postgres": "a" * 64, "redis": "b" * 64, "worker": "c" * 64
    }
    assert fixture.settings["fixture"] == "pdf"
    assert fixture.settings["target"]["postgres_system_id"] == "12345"
    assert fixture.settings["target"]["redis_run_id"] == "d" * 40
    command_text = str([args for args, _ in args_seen])
    assert fixture.settings["admin_password"] not in command_text
    assert fixture.settings["target"]["database_url"] not in command_text


@pytest.mark.parametrize("method", ["write", "verify"])
def test_evidence_failure_retains_resources_after_restart(tmp_path, monkeypatch, method):
    ledger = RunLedger(tmp_path / "runs.sqlite")
    fake = FakeProvisioner()
    worker_manager = _manager(ledger, fake)
    request = _request()

    def reject(*_args):
        raise OSError("private credential")

    monkeypatch.setattr(worker_manager.archive, method, reject)
    reply = worker_manager.execute(request)
    assert reply == {"run_id": str(request.run_id), "state": "unknown"}
    assert all(call[0] != "cleanup" for call in fake.calls)
    assert len(ledger.resources(request.run_id)) == 3
    restarted = _manager(RunLedger(ledger.path), fake)
    with pytest.raises(CapacityUnavailable):
        restarted.execute(_request())
    with pytest.raises(DuplicateRun):
        restarted.execute(request)


def test_completed_result_requires_worker_logs_and_inventory(tmp_path, monkeypatch):
    ledger = RunLedger(tmp_path / "runs.sqlite")
    fake = FakeProvisioner()
    real = fake.evidence

    def incomplete(*args):
        return {**real(*args), "phases": []}

    monkeypatch.setattr(fake, "evidence", incomplete)
    assert _manager(ledger, fake).execute(_request())["state"] == "unknown"
    assert not ledger.available()
    assert all(call[0] != "cleanup" for call in fake.calls)


@pytest.mark.parametrize("timeout", [False, True])
def test_cleanup_stop_failure_never_removes_or_forces(monkeypatch, timeout):
    provisioner = object.__new__(DockerProvisioner)
    run_id, cid = uuid4(), "a" * 64
    data = {
        "Id": cid, "Config": {"Labels": provisioner._labels(run_id, "owner", "worker")},
        "State": {"Status": "running", "Running": True},
    }
    calls = []

    def docker(args, _deadline):
        calls.append(args)
        if args[0] == "inspect":
            return json.dumps([data])
        if timeout:
            raise subprocess.TimeoutExpired(args, 30)
        raise RuntimeError("stop failed")

    monkeypatch.setattr(provisioner, "_docker", docker)
    with pytest.raises(subprocess.TimeoutExpired if timeout else RuntimeError):
        provisioner.cleanup(run_id, "owner", {"worker": cid})
    assert [cmd for cmd in calls if cmd[0] != "inspect"] == [
        ["stop", "--signal", "SIGTERM", "--time", "-1", cid]
    ]
    assert provisioner.cleanup_remaining == {"worker": cid}
    data["Id"] = "b" * 64
    calls.clear()
    with pytest.raises(RuntimeError, match="identity mismatch"):
        provisioner.cleanup(run_id, "owner", {"worker": cid})
    assert all(cmd[0] == "inspect" for cmd in calls)


def test_cleanup_confirms_graceful_stop_before_plain_remove(monkeypatch):
    provisioner = object.__new__(DockerProvisioner)
    run_id, cid = uuid4(), "a" * 64
    data = {
        "Id": cid, "Config": {"Labels": provisioner._labels(run_id, "owner", "worker")},
        "State": {"Status": "running", "Running": True},
    }
    calls = []

    def docker(args, _deadline):
        calls.append(args[0])
        if args[0] == "inspect":
            return json.dumps([data])
        if args[0] == "stop":
            assert args == ["stop", "--signal", "SIGTERM", "--time", "-1", cid]
            data["State"] = {"Status": "exited", "Running": False}
        if args[0] == "rm":
            assert args == ["rm", cid]
        return ""

    monkeypatch.setattr(provisioner, "_docker", docker)
    provisioner.cleanup(run_id, "owner", {"worker": cid})
    assert calls == ["inspect", "inspect", "stop", "inspect", "rm"]
    assert provisioner.cleanup_remaining == {}


def test_archive_validates_paths_prevents_overwrite_and_detects_tampering(tmp_path):
    root = tmp_path / "archive"
    root.mkdir()
    with pytest.raises(ValueError):
        evidence.EvidenceArchive(root, tmp_path)
    archive = evidence.EvidenceArchive(root, Path.cwd())
    run_id = uuid4()
    archive.begin(run_id)
    with pytest.raises((ValueError, FileExistsError)):
        archive.begin(run_id)
    with pytest.raises(ValueError):
        archive.write(run_id, "../private", {})
    sha = archive.write(run_id, "before-cleanup.json", {"status": "recorded"})
    archive.verify(run_id, "before-cleanup.json", sha)
    with pytest.raises(FileExistsError):
        archive.write(run_id, "before-cleanup.json", {"status": "replacement"})
    (root / str(run_id) / "before-cleanup.json").write_text("{}")
    with pytest.raises(ValueError, match="verification"):
        archive.verify(run_id, "before-cleanup.json", sha)


@pytest.mark.parametrize("windows, expected", [(True, {}), (False, {"mode": 0o700})])
def test_archive_directory_creation_and_acl_order(tmp_path, monkeypatch, windows, expected):
    archive = evidence.EvidenceArchive(tmp_path.resolve(), Path.cwd())
    run_id = uuid4()
    calls = []
    monkeypatch.setattr(evidence, "_WINDOWS", windows)
    monkeypatch.setattr(evidence, "_private", lambda path: calls.append(("acl", path)))
    monkeypatch.setattr(Path, "mkdir", lambda path, **opts: calls.append(("mkdir", path, opts)))
    archive.begin(run_id)
    child = archive.root / str(run_id)
    assert calls == [
        ("acl", archive.root), ("mkdir", child, {"exist_ok": False, **expected}), ("acl", child)
    ]


@pytest.mark.parametrize("rejected", ["root", "child"])
def test_acl_rejection_blocks_evidence_and_cleanup(tmp_path, monkeypatch, rejected):
    ledger = RunLedger(tmp_path / "runs.sqlite")
    provisioner = FakeProvisioner()
    worker_manager = _manager(ledger, provisioner)
    root = worker_manager.archive.root

    def refuse(path):
        if (path == root) == (rejected == "root"):
            raise PermissionError("unsafe ACL")

    monkeypatch.setattr(evidence, "_private", refuse)
    request = _request()
    assert worker_manager.execute(request)["state"] == "unknown"
    assert provisioner.calls == []
    assert not ledger.available()
    assert not (root / str(request.run_id) / "before-cleanup.json").exists()


def test_write_rechecks_changed_child_acl(tmp_path, monkeypatch):
    archive = evidence.EvidenceArchive(tmp_path.resolve(), Path.cwd())
    run_id = uuid4()
    archive.begin(run_id)
    child = archive.root / str(run_id)

    def refuse(path):
        if path == child:
            raise PermissionError("changed ACL")

    monkeypatch.setattr(evidence, "_private", refuse)
    with pytest.raises(PermissionError, match="changed ACL"):
        archive.write(run_id, "before-cleanup.json", {})
    assert not list(child.iterdir())


def test_migration_exitcode_and_filtered_streams_separate_from_result(monkeypatch, capsys):
    target = SimulationTarget("private-database-url", "private-redis-url", "1", "2")
    marker = "INFO  [alembic.runtime.migration] Context impl PostgresqlImpl."
    monkeypatch.setattr(
        worker_entry.subprocess, "run",
        lambda *args, **kwargs: subprocess.CompletedProcess(
            args, 2, stdout=(marker + "\nsecret jwt").encode(),
            stderr=(marker + "\npassword=secret").encode(),
        ),
    )
    with pytest.raises(subprocess.CalledProcessError):
        worker_entry._migrate(target)
    captured = capsys.readouterr()
    assert captured.out == ""
    [record] = evidence.read_phase_records(captured.err)
    assert record["phase"] == "migration" and record["exit_code"] == 2
    assert record["stdout"] == record["stderr"] == [marker]
    assert record["stdout_redacted"] and record["stderr_redacted"]
    assert "secret" not in captured.err


def test_worker_emits_result_on_stdout_and_audit_on_stderr(monkeypatch, capsys):
    payload = json.dumps({
        "target": {"database_url": "private-postgres", "redis_url": "private-redis",
                   "postgres_system_id": "1", "redis_run_id": "2"},
        "scenario": "quieter", "fixture": "markdown", "admin_password": "private-password",
    }).encode()
    monkeypatch.setattr(worker_entry.sys, "argv", ["worker_entry", "run"])
    monkeypatch.setattr(worker_entry.sys, "stdin", SimpleNamespace(buffer=io.BytesIO(payload)))
    monkeypatch.setattr(worker_entry, "execute_on_worker", lambda *_a, **_k: _result())
    worker_entry.main()
    captured = capsys.readouterr()
    assert json.loads(captured.out)["state"] == "completed"
    [record] = evidence.read_phase_records(captured.err)
    assert (record["phase"], record["exit_code"]) == ("runner", 0)
    assert "private" not in captured.out + captured.err
