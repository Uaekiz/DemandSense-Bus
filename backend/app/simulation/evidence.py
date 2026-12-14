"""Private run evidence. Never archive raw process output or Docker metadata."""

import hashlib
import json
import os
import re
import stat
import subprocess
import tempfile
from pathlib import Path
from uuid import UUID

_MAX_RECORD_BYTES = 512 * 1024
_WINDOWS = os.name == "nt"
_FILES = {"before-cleanup.json", "cleanup.json"}
_PHASES = {"postgres", "redis", "worker", "migration", "seed", "runner"}
_ALEMBIC_LINES = {
    "INFO  [alembic.runtime.migration] Context impl PostgresqlImpl.",
    "INFO  [alembic.runtime.migration] Will assume transactional DDL.",
}


def phase_record(phase: str, exit_code: int | None, stdout: str = "", stderr: str = "") -> dict:
    """Retain known log markers only. Exception text and unknown lines are omitted."""
    if phase not in _PHASES:
        raise ValueError("Invalid evidence phase.")
    if exit_code is not None and (type(exit_code) is not int or not -255 <= exit_code <= 255):
        raise ValueError("Invalid evidence exit code.")
    record = {"phase": phase, "exit_code": exit_code}
    for name, content in (("stdout", stdout), ("stderr", stderr)):
        lines = content[:8192].splitlines()
        allowed = [line for line in lines if phase == "migration" and line in _ALEMBIC_LINES][:16]
        record[name] = allowed
        record[name + "_redacted"] = len(content) > 8192 or len(allowed) != len(lines)
    return record


def read_phase_records(stderr: str) -> list[dict]:
    records = []
    for line in stderr[-32768:].splitlines()[-32:]:
        try:
            value = json.loads(line)
            if not isinstance(value, dict):
                continue
            record = phase_record(
                value["phase"], value["exit_code"],
                "\n".join(value["stdout"]), "\n".join(value["stderr"]),
            )
            for stream in ("stdout", "stderr"):
                flag = stream + "_redacted"
                record[flag] |= value.get(flag) is True
            records.append(record)
        except (TypeError, KeyError, ValueError):
            continue
    return records


def _private(path: Path) -> None:
    if os.name != "nt":
        info = path.stat()
        if info.st_uid != os.getuid() or stat.S_IMODE(info.st_mode) & 0o077:
            raise ValueError("Evidence directory must be private to the manager account.")
        return
    # Check the effective DACL, including inherited rules. The operator creates the root.
    exe = Path(os.environ.get("SystemRoot", r"C:\Windows")) / (
        "System32/WindowsPowerShell/v1.0/powershell.exe"
    )
    command = (
        "$ErrorActionPreference='Stop';"
        "$acl=Get-Acl -LiteralPath $env:SIMULATION_EVIDENCE_ACL_PATH;"
        "$user=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value;"
        "$trusted=@($user,'S-1-5-18','S-1-5-32-544');"
        "if ($acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -notin $trusted) {exit 1};"
        "$rules=$acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier]);"
        "if($rules.Count -eq 0){exit 1};"
        "foreach($rule in $rules){"
        "if($rule.AccessControlType -eq 'Allow' -and $rule.IdentityReference.Value -notin $trusted){exit 1}}"
    )
    subprocess.run(
        [str(exe), "-NoProfile", "-NonInteractive", "-Command", command],
        env={**os.environ, "SIMULATION_EVIDENCE_ACL_PATH": str(path)},
        capture_output=True, timeout=5, check=True,
    )


def _sync_directory(path: Path) -> None:
    if os.name != "nt":
        fd = os.open(path, os.O_RDONLY | os.O_DIRECTORY)
        try:
            os.fsync(fd)
        finally:
            os.close(fd)


def _redirected(path: Path) -> bool:
    try:
        info = path.lstat()
    except FileNotFoundError:
        return False
    return stat.S_ISLNK(info.st_mode) or bool(
        getattr(info, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT
    )


class EvidenceArchive:
    def __init__(self, root: Path, repository: Path):
        if not root.is_absolute() or ".." in root.parts:
            raise ValueError("An absolute evidence directory is required.")
        if any(_redirected(part) for part in (root, *root.parents)):
            raise ValueError("Evidence paths cannot use symbolic links or reparse points.")
        self.root = root.resolve(strict=True)
        if (
            not self.root.is_dir() or self.root.is_relative_to(repository.resolve())
            or any((part / ".git").exists() for part in (self.root, *self.root.parents))
        ):
            raise ValueError("Evidence must be stored outside the repository.")
        _private(self.root)

    def begin(self, run_id: UUID) -> None:
        directory = self._directory(run_id)
        _private(self.root)
        if _WINDOWS:
            # An explicit 0700 on Windows replaces inheritance with an OWNER RIGHTS ACE.
            directory.mkdir(exist_ok=False)
        else:
            directory.mkdir(mode=0o700, exist_ok=False)
        _private(self._directory(run_id))
        _sync_directory(self.root)

    def _directory(self, run_id: UUID) -> Path:
        if not isinstance(run_id, UUID):
            raise ValueError("A UUID run ID is required.")
        directory = self.root / str(run_id)
        if any(_redirected(part) for part in (directory, self.root, *self.root.parents)):
            raise ValueError("Invalid run evidence path.")
        return directory

    def write(self, run_id: UUID, filename: str, value: dict) -> str:
        if filename not in _FILES:
            raise ValueError("Invalid evidence filename.")
        directory = self._directory(run_id)
        _private(self.root)
        _private(directory)
        payload = (json.dumps(value, sort_keys=True, allow_nan=False) + "\n").encode()
        if len(payload) > _MAX_RECORD_BYTES:
            raise ValueError("Run evidence exceeds its storage limit.")
        expected = hashlib.sha256(payload).hexdigest()
        with tempfile.NamedTemporaryFile(dir=directory, delete=False) as stream:
            scratch = Path(stream.name)
            try:
                stream.write(payload)
                stream.flush()
                os.fsync(stream.fileno())
                stream.close()
                # Publish atomically and refuse to replace any existing evidence.
                os.link(scratch, directory / filename)
                _sync_directory(directory)
            finally:
                scratch.unlink(missing_ok=True)
        return expected

    def verify(self, run_id: UUID, filename: str, expected: str) -> None:
        if filename not in _FILES or not re.fullmatch(r"[a-f0-9]{64}", expected):
            raise ValueError("Invalid evidence reference.")
        target = self._directory(run_id) / filename
        if _redirected(target) or not target.is_file():
            raise ValueError("Evidence file is missing or unsafe.")
        with target.open("rb") as stream:
            payload = stream.read(_MAX_RECORD_BYTES + 1)
        if len(payload) > _MAX_RECORD_BYTES or hashlib.sha256(payload).hexdigest() != expected:
            raise ValueError("Run evidence did not pass verification.")
