"""API-side transport for the optional local simulation manager."""

import http.client
import hmac
import json
import os
import re
import secrets
import time
from dataclasses import dataclass, field
from pathlib import Path
from uuid import UUID

from pydantic import TypeAdapter

from app.schemas.admin import ScenarioName
from app.services.admin import SimulationWorkerUnavailable
from app.simulation.runner import Fixture, SimulationFailed, SimulationResult

MAX_REPLY_BYTES = 65536
RESULT = TypeAdapter(SimulationResult)


def sign_message(token: str, kind: str, nonce: str, context: str, payload: bytes) -> str:
    prefix = f"{kind}\n{nonce}\n{context}\n".encode("ascii")
    return hmac.digest(bytes.fromhex(token), prefix + payload, "sha256").hex()


def read_manager_token(path: Path) -> str:
    with path.open("rb") as source:
        token = source.read(129).strip()
    if not re.fullmatch(rb"[a-f0-9]{64}", token):
        raise ValueError("Invalid simulation manager token file.")
    return token.decode("ascii")


def manager_port(value: str) -> int:
    port = int(value)
    if not 1024 <= port <= 65535:
        raise ValueError("Invalid simulation manager port.")
    return port


class WorkerOutcomeUnknown(RuntimeError):
    """The API cannot confirm the result of a dispatched request."""


class ProvisioningFailed(RuntimeError):
    """Provisioning finished unsuccessfully with no ambiguous Docker operation."""


@dataclass(frozen=True)
class LocalSimulationProvider:
    port: int
    token: str = field(repr=False)
    timeout: float = 240

    @classmethod
    def from_environment(cls) -> "LocalSimulationProvider | None":
        try:
            return cls(
                manager_port(os.environ["SIMULATION_MANAGER_PORT"]),
                read_manager_token(Path(os.environ["SIMULATION_MANAGER_TOKEN_FILE"])),
            )
        except (KeyError, OSError, ValueError):
            return None

    def execute(self, *, run_id: UUID, scenario: ScenarioName, fixture: Fixture) -> SimulationResult:
        body = json.dumps({
            "run_id": str(run_id), "scenario": scenario, "fixture": fixture.name.lower(),
        }).encode()
        nonce = f"{int(time.time())}.{secrets.token_hex(16)}"
        connection = http.client.HTTPConnection("127.0.0.1", self.port, timeout=self.timeout)
        try:
            try:
                connection.connect()
            except OSError:
                raise SimulationWorkerUnavailable("The simulation manager cannot be reached.") from None
            try:
                connection.request("POST", "/runs", body=body, headers={
                    "Authorization": "HMAC " + sign_message(self.token, "request", nonce, "POST /runs", body),
                    "X-Simulation-Nonce": nonce, "Content-Type": "application/json",
                })
                response = connection.getresponse()
                payload = response.read(MAX_REPLY_BYTES + 1)
                if len(payload) > MAX_REPLY_BYTES:
                    raise WorkerOutcomeUnknown("The simulation manager response is invalid.")
                signature = sign_message(self.token, "response", nonce, str(response.status), payload)
                received = response.getheader("X-Simulation-Signature", "").encode("utf-8")
                if not hmac.compare_digest(received, signature.encode("ascii")):
                    raise WorkerOutcomeUnknown("The simulation manager response could not be authenticated.")
                if response.status in (400, 409, 429, 503):
                    raise SimulationWorkerUnavailable("The simulation manager refused dispatch.")
                if response.status != 200:
                    raise WorkerOutcomeUnknown("The simulation manager response is unavailable.")
                return self._result(json.loads(payload), run_id)
            except (OSError, http.client.HTTPException, ValueError, KeyError, TypeError):
                raise WorkerOutcomeUnknown("The simulation outcome could not be confirmed.") from None
        finally:
            connection.close()

    @staticmethod
    def _result(reply: dict, run_id: UUID) -> SimulationResult:
        if not isinstance(reply, dict) or reply.get("run_id") != str(run_id):
            raise WorkerOutcomeUnknown("The simulation reply does not match the request.")
        if reply.get("state") == "completed":
            return RESULT.validate_python(reply["result"])
        if reply.get("state") == "failed":
            attempted, confirmed = reply["attempted_events"], reply["confirmed_events"]
            if type(attempted) is int and type(confirmed) is int and 0 <= confirmed <= attempted <= 31:
                raise SimulationFailed("worker execution", attempted, confirmed, "Worker run failed.")
        raise WorkerOutcomeUnknown("The simulation outcome could not be confirmed.")
