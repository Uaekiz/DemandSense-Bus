"""Host-side provisioning of one disposable, loopback-only fixture."""

import hashlib
import json
import os
import re
import secrets
import subprocess
import time
from dataclasses import dataclass, field
from pathlib import Path
from uuid import UUID

from app.simulation.evidence import phase_record, read_phase_records
from app.simulation.manager import RunLedger, RunRequest
from app.simulation.provider import RESULT, ProvisioningFailed
from app.simulation.runner import Fixture, SimulationFailed, SimulationResult

_CONTAINER_ID = re.compile(r"[a-f0-9]{64}")
_IMAGE_ID = re.compile(r"sha256:[a-f0-9]{64}")
_LABEL = "io.demandsense.simulation"
_ROLES = ("worker", "redis", "postgres")


@dataclass(frozen=True)
class DockerFixture:
    worker_id: str
    settings: dict = field(repr=False)


class DockerProvisioner:
    preparation_timeout = 120
    execution_timeout = 45
    cleanup_timeout = 30

    def __init__(
        self, docker: Path, snapshot: Path, manifest: Path, postgres: str, redis: str, runner: str,
    ):
        if not docker.is_absolute() or not docker.is_file():
            raise ValueError("An absolute Docker executable path is required.")
        if not all(_IMAGE_ID.fullmatch(image) for image in (postgres, redis, runner)):
            raise ValueError("Simulation images must be pinned to full local image IDs.")
        self.docker = str(docker)
        self.host = (
            "npipe:////./pipe/dockerDesktopLinuxEngine" if os.name == "nt"
            else "unix:///var/run/docker.sock"
        )
        self.snapshot = snapshot.resolve(strict=True)
        if "," in str(self.snapshot):
            raise ValueError("Unsupported snapshot mount path.")
        self.manifest = json.loads(manifest.read_text(encoding="utf-8"))
        self.images = (postgres, redis, runner)
        self._verify_snapshot()
        for image_id in self.images:
            observed = self._docker(["image", "inspect", "--format", "{{.Id}}", image_id],
                                    time.monotonic() + 5)
            if observed.strip() != image_id:
                raise ValueError("A pinned Docker image is unavailable.")

    def _verify_snapshot(self) -> None:
        observed = {}
        for root, dirs, files in os.walk(self.snapshot, followlinks=False):
            for name in dirs + files:
                child = Path(root, name)
                if (
                    child.is_symlink() or child.is_junction() or name.startswith(".")
                    or name == "__pycache__"
                ):
                    raise ProvisioningFailed("The snapshot contains an unsafe entry.")
            for name in files:
                child = Path(root, name)
                if not child.is_file():
                    raise ProvisioningFailed("The snapshot contains a non-regular file.")
                observed[child.relative_to(self.snapshot).as_posix()] = hashlib.sha256(
                    child.read_bytes()
                ).hexdigest()
        if (
            observed != self.manifest
            or "app/simulation/worker_entry.py" not in observed
            or "alembic.ini" not in observed
        ):
            raise ProvisioningFailed("The immutable snapshot does not match its manifest.")

    def _docker(self, args, deadline, *, payload=None, extra_env=None, allow_failure=False,
                worker_logs=False):
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise TimeoutError("Simulation Docker deadline expired.")
        env = {key: value for key, value in os.environ.items() if not key.startswith("DOCKER_")}
        if extra_env:
            env.update(extra_env)
        try:
            result = subprocess.run(
                [self.docker, "--host", self.host, *args], input=payload,
                capture_output=True, text=True, encoding="utf-8", errors="replace",
                env=env, timeout=remaining, check=False,
            )
        except subprocess.TimeoutExpired as exc:
            if worker_logs and exc.stderr:
                stderr = exc.stderr
                if isinstance(stderr, bytes):
                    stderr = stderr[-32768:].decode("utf-8", "replace")
                self.phase_records.extend(read_phase_records(stderr))
            raise
        if worker_logs:
            self.phase_records.extend(read_phase_records(result.stderr))
        if result.returncode:
            if allow_failure:
                return None
            # Docker output may contain settings or SQL. Keep it inside this boundary.
            raise RuntimeError("A simulation Docker command failed.")
        return result.stdout

    @staticmethod
    def _labels(run_id, owner, role):
        return {f"{_LABEL}.run": str(run_id), f"{_LABEL}.owner": owner, f"{_LABEL}.role": role}

    def _create(self, run_id, owner, ledger, role, deadline, options, *, extra_env=None):
        labels = self._labels(run_id, owner, role)
        args = ["create", "--pull", "never", "--name", f"ds-sim-{run_id.hex}-{role}"]
        for key, value in labels.items():
            args.extend(("--label", f"{key}={value}"))
        container_id = self._docker(args + options, deadline, extra_env=extra_env).strip()
        if not _CONTAINER_ID.fullmatch(container_id):
            raise RuntimeError("Docker returned an unexpected container identity.")
        ledger.resource(run_id, role, container_id)
        self._docker(["start", container_id], deadline)
        return container_id

    def _inspect(self, container_id, deadline):
        if not _CONTAINER_ID.fullmatch(container_id):
            raise ValueError("Invalid container ID.")
        [data] = json.loads(self._docker(["inspect", "--type", "container", container_id], deadline))
        if data["Id"] != container_id:
            raise RuntimeError("Container identity mismatch.")
        return data

    def _verify_container(self, container_id, run_id, owner, role, network, deadline):
        data = self._inspect(container_id, deadline)
        config = data["HostConfig"]
        labels = data["Config"]["Labels"]
        if (
            any(labels.get(k) != v for k, v in self._labels(run_id, owner, role).items())
            or not data["State"]["Running"] or config["Privileged"]
            or config["NetworkMode"] != network or config.get("PortBindings")
            or config.get("PublishAllPorts") or config.get("VolumesFrom")
        ):
            raise RuntimeError("Unexpected simulation container configuration.")
        mounts = [mount for mount in data["Mounts"] if mount["Type"] != "tmpfs"]
        if role == "worker":
            if len(mounts) != 1 or any(
                mount["Type"] != "bind" or mount["Destination"] != "/work" or mount["RW"]
                for mount in mounts
            ):
                raise RuntimeError("Unexpected worker source mount.")
        elif mounts:
            raise RuntimeError("Unexpected simulation data mount.")

    def _ready(self, command, deadline):
        while time.monotonic() < deadline:
            result = self._docker(command, min(deadline, time.monotonic() + 5), allow_failure=True)
            if result is not None:
                return
            time.sleep(0.25)
        raise ProvisioningFailed("A fixture service did not become ready.")

    def ready(self) -> bool:
        return bool(self._docker(
            ["version", "--format", "{{.Server.Version}}"], time.monotonic() + 3,
            allow_failure=True,
        ))

    def prepare(self, request: RunRequest, owner: str, ledger: RunLedger) -> DockerFixture:
        self.phase_records = []
        deadline = time.monotonic() + self.preparation_timeout
        self._verify_snapshot()
        pg_image, redis_image, worker_image = self.images
        run_id = request.run_id
        admin_password, database_password, redis_password = (secrets.token_hex(24) for _ in range(3))
        self.phase_records.append(phase_record("postgres", None))
        postgres = self._create(run_id, owner, ledger, "postgres", deadline, [
            "--network", "none", "--security-opt", "no-new-privileges",
            "--memory", "256m", "--cpus", "1", "--pids-limit", "128",
            "--tmpfs", "/var/lib/postgresql/data:rw,size=128m",
            "--env", "POSTGRES_PASSWORD", pg_image, "postgres", "-c", "listen_addresses=127.0.0.1",
        ], extra_env={"POSTGRES_PASSWORD": secrets.token_hex(24)})
        network = f"container:{postgres}"
        self._verify_container(postgres, run_id, owner, "postgres", "none", deadline)
        self._ready(["exec", postgres, "pg_isready", "-h", "127.0.0.1", "-q"], deadline)
        psql = ["exec", "-i", postgres, "psql", "-XqAt", "-v", "ON_ERROR_STOP=1", "-U", "postgres"]
        self._docker(psql + ["-d", "postgres"], deadline, payload=(
            f"CREATE ROLE fixture LOGIN PASSWORD '{database_password}';\n"
            "CREATE DATABASE demandsense_simulation OWNER fixture;\n"
        ))
        postgres_id = self._docker(psql + ["-d", "demandsense_simulation"], deadline, payload=(
            "GRANT EXECUTE ON FUNCTION pg_catalog.pg_control_system() TO fixture;\n"
            "SELECT system_identifier FROM pg_catalog.pg_control_system();\n"
        )).strip()
        self.phase_records.append(phase_record("postgres", 0))
        self.phase_records.append(phase_record("redis", None))
        redis = self._create(run_id, owner, ledger, "redis", deadline, [
            "--network", network, "--security-opt", "no-new-privileges",
            "--memory", "96m", "--cpus", "1", "--pids-limit", "64",
            "--tmpfs", "/data:rw,size=32m", "--env", "FIXTURE_REDIS_PASSWORD", redis_image,
            "sh", "-c", 'exec redis-server --bind 127.0.0.1 --save "" --appendonly no '
            '--requirepass "$FIXTURE_REDIS_PASSWORD"',
        ], extra_env={"FIXTURE_REDIS_PASSWORD": redis_password})
        self._verify_container(redis, run_id, owner, "redis", network, deadline)
        redis_cli = ["exec", redis, "sh", "-c",
                     'REDISCLI_AUTH="$FIXTURE_REDIS_PASSWORD" redis-cli --raw INFO server']
        self._ready(redis_cli, deadline)
        redis_info = self._docker(redis_cli, deadline)
        redis_id = re.search(r"^run_id:([a-f0-9]{40})\s*$", redis_info, re.MULTILINE)
        if not postgres_id.isdecimal() or redis_id is None:
            raise ProvisioningFailed("Fixture service identity could not be established.")
        self.phase_records.append(phase_record("redis", 0))
        self.phase_records.append(phase_record("worker", None))
        worker = self._create(run_id, owner, ledger, "worker", deadline, [
            "--network", network, "--init", "--security-opt", "no-new-privileges", "--cap-drop", "ALL",
            "--memory", "256m", "--cpus", "1", "--pids-limit", "128",
            "--read-only", "--user", "65534:65534", "--tmpfs", "/tmp:rw,size=64m",
            "--mount", f"type=bind,source={self.snapshot},target=/work,readonly",
            "--workdir", "/work", "--entrypoint", "sleep", worker_image, "infinity",
        ])
        self._verify_container(worker, run_id, owner, "worker", network, deadline)
        self.phase_records.append(phase_record("worker", 0))
        settings = {
            "target": {
                "database_url": f"postgresql+psycopg://fixture:{database_password}@127.0.0.1:5432/demandsense_simulation",
                "redis_url": f"redis://:{redis_password}@127.0.0.1:6379/0",
                "postgres_system_id": postgres_id, "redis_run_id": redis_id.group(1),
            },
            "admin_password": admin_password, "fixture": request.fixture, "scenario": request.scenario,
        }
        if json.loads(self._worker(worker, "prepare", settings, deadline)) != {"state": "prepared"}:
            raise ProvisioningFailed("The worker could not prepare its fixture.")
        return DockerFixture(worker, settings)

    def _worker(self, worker, action, settings, deadline):
        return self._docker(
            ["exec", "-i", worker, "python", "-B", "-m", "app.simulation.worker_entry", action],
            deadline, payload=json.dumps(settings), worker_logs=True,
        )

    def run(self, fixture: DockerFixture, scenario, profile: Fixture) -> SimulationResult:
        if (fixture.settings["scenario"], fixture.settings["fixture"]) != (scenario, profile.name.lower()):
            raise ValueError("The worker request does not match the provisioned fixture.")
        output = self._worker(fixture.worker_id, "run", fixture.settings,
                              time.monotonic() + self.execution_timeout)
        reply = json.loads(output)
        if reply["state"] == "completed":
            return RESULT.validate_python(reply["result"])
        if reply["state"] == "failed":
            attempted, confirmed = reply["attempted_events"], reply["confirmed_events"]
            if type(attempted) is int and type(confirmed) is int and 0 <= confirmed <= attempted <= 31:
                raise SimulationFailed("worker execution", attempted, confirmed, "Worker run failed.")
        raise RuntimeError("Unexpected simulation worker response.")

    def _owned(self, run_id, owner, role, container_id, deadline):
        if role not in _ROLES:
            raise ValueError("Unexpected fixture resource role.")
        data = self._inspect(container_id, deadline)
        labels = self._labels(run_id, owner, role)
        if any((data["Config"].get("Labels") or {}).get(k) != v for k, v in labels.items()):
            raise RuntimeError("Cleanup refused a container outside this run.")
        return data, labels

    def evidence(self, run_id, owner, resources):
        deadline = time.monotonic() + self.cleanup_timeout
        inventory = {}
        for role, cid in resources.items():
            try:
                data, labels = self._owned(run_id, owner, role, cid, deadline)
                status = data["State"]["Status"]
                inventory[role] = {
                    "id": cid, "status": status if status in ("running", "exited", "created") else "other",
                    "labels": labels,
                }
            except Exception:
                inventory[role] = {"id": cid, "status": "unverified"}
        return {
            "inventory": inventory, "source_sha256": self.manifest,
            "phases": self.phase_records,
        }

    def cleanup(self, run_id: UUID, owner: str, resources: dict[str, str]) -> None:
        deadline = time.monotonic() + self.cleanup_timeout
        self.cleanup_remaining = dict(resources)

        def safe_state(role):
            data, _ = self._owned(run_id, owner, role, resources[role], deadline)
            state = data["State"]
            if (
                state["Status"] not in ("running", "exited", "created")
                or state.get("Paused") or state.get("Restarting") or state.get("Dead")
                or data.get("ExecIDs")
            ):
                raise RuntimeError("Fixture container is not safe to stop.")
            return state

        # Validate the whole inventory before stopping or removing any container.
        for role in resources:
            safe_state(role)
        for role in _ROLES:
            if role in resources:
                cid = resources[role]
                if safe_state(role)["Running"]:
                    # Bound the client wait with the deadline without making Docker send SIGKILL.
                    self._docker(["stop", "--signal", "SIGTERM", "--time", "-1", cid], deadline)
                if safe_state(role)["Running"]:
                    raise RuntimeError("Fixture container is still running.")
                self._docker(["rm", cid], deadline)
                del self.cleanup_remaining[role]
