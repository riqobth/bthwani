"""Keep the last verified API serving while a new development build fails."""
import hashlib
import json
import os
from pathlib import Path
import signal
import socket
import subprocess
import sys

from sql_sources import check_schema


class APIPaths:
    """Artifacts belong to the selected local profile."""

    def __init__(self, state):
        self.root = Path(state) / "api"
        self.binary = self.root / "backend"
        self.record = self.root / "backend.build.json"
        self.candidate = self.root / "backend-candidate"
        self.qualification = self.root / "backend-qualification"
        self.running = self.root / "backend.running.json"
        self.air = self.root / "air"


def digest(path):
    with path.open("rb") as source:
        return hashlib.file_digest(source, "sha256").hexdigest()


def source_fingerprint(backend):
    """Hash the API's source and generation inputs, including untracked local files."""
    backend = Path(backend).resolve()
    tools = backend.parent / "infra/dev"
    paths = [backend / name for name in ("go.mod", "go.sum", ".air.toml", "sqlc.yaml", "contracts/http/openapi.json")]
    paths.extend(tools / name for name in ("build.py", "sql_sources.py", "live_api.py"))
    for directory in (backend / "cmd/api", backend / "cmd/validate-contract", backend / "internal"):
        paths.extend(p for p in directory.rglob("*.go") if not p.name.endswith("_test.go"))
    paths.extend(p for p in (backend / "internal/modules").glob("*/internal/queries/*.sql"))
    fingerprint = hashlib.sha256()
    for path in sorted(paths):
        fingerprint.update(str(path.relative_to(backend.parent)).encode() + b"\0")
        fingerprint.update(bytes.fromhex(digest(path)))
    return fingerprint.hexdigest()


def write_record(record, data):
    temporary = record.with_suffix(".next")
    temporary.write_text(json.dumps(data))
    temporary.replace(record)


def record_build(binary, record, applied, source):
    write_record(record, {"binary": digest(binary), "schema": hashlib.sha256(applied.read_bytes()).hexdigest(),
                          "source": source})


def verified(binary, record, applied, backend):
    try:
        data = json.loads(record.read_text())
        return (data["binary"] == digest(binary)
                and data["schema"] == hashlib.sha256(applied.read_bytes()).hexdigest()
                and data["source"] == source_fingerprint(backend))
    except (OSError, ValueError, KeyError, TypeError):
        return False


def running_binary_matches(binary, pid):
    """Confirm that the serving process still executes the recorded binary inode."""
    try:
        return isinstance(pid, int) and pid > 0 and os.path.samefile(binary, f"/proc/{pid}/exe")
    except (OSError, ValueError, TypeError):
        return False


def current_build_error(backend, applied):
    backend = Path(backend)
    paths = APIPaths(applied.parent)
    if not verified(paths.binary, paths.record, applied, backend):
        return "API build does not match current sources or schema. Inspect API logs and run ./dev live up."
    try:
        pid = json.loads(paths.running.read_text())["pid"]
    except (OSError, ValueError, KeyError, TypeError):
        return "API process is not recorded. Run ./dev live up."
    if not running_binary_matches(paths.binary, pid):
        return "API is serving an older build or has stopped. Run ./dev live up."
    return None


def listener_running():
    address = os.environ.get("BTHWANI_API_LISTEN", "")
    host, _, port = address.partition(":")
    if host != "127.0.0.1" or not port.isdigit():
        return False
    try:
        with socket.create_connection((host, int(port)), timeout=0.3):
            return True
    except (OSError, OverflowError, ValueError):
        return False


def compile_candidate(applied, target):
    target.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    subprocess.run([sys.executable, "-B", "../infra/dev/build.py"], check=True)
    source = source_fingerprint(Path("."))
    subprocess.run(["go", "build", "-mod=readonly", "-o", str(target), "./cmd/api"], check=True)
    if check_schema() != applied.read_bytes() or source_fingerprint(Path(".")) != source:
        raise RuntimeError("sources or schema changed during API build")
    return source


def build_candidate(applied):
    paths = APIPaths(applied.parent)
    try:
        source = compile_candidate(applied, paths.candidate)
        paths.candidate.replace(paths.binary)
        record_build(paths.binary, paths.record, applied, source)
        return
    except (OSError, subprocess.CalledProcessError, SystemExit, RuntimeError) as error:
        paths.candidate.unlink(missing_ok=True)
        print(f"API build failed ({type(error).__name__}); see build output.", flush=True)
        if listener_running():
            # Air cancels this command when a newer source change arrives.
            # Returning would make Air stop the healthy process.
            print("Keeping the previous API running until the next edit.", flush=True)
            while True:
                signal.pause()
        raise SystemExit(1) from error


def qualify_candidate(applied):
    """Check a replacement without disturbing the currently serving binary."""
    paths = APIPaths(applied.parent)
    try:
        compile_candidate(applied, paths.qualification)
    finally:
        paths.qualification.unlink(missing_ok=True)


def main():
    applied = Path(os.environ["LIVE_STATE"]) / "applied"
    if sys.argv[1:] == ["build"]:
        build_candidate(applied)
    elif sys.argv[1:] == ["validate"]:
        qualify_candidate(applied)
    elif sys.argv[1:] == ["run"]:
        paths = APIPaths(applied.parent)
        if not verified(paths.binary, paths.record, applied, Path(".")):
            raise SystemExit("No verified API build for the current sources and schema. Fix the build and retry.")
        write_record(paths.running, {"pid": os.getpid()})
        os.execv(str(paths.binary), [str(paths.binary)])
    else:
        raise SystemExit("usage: live_api.py build|validate|run")


if __name__ == "__main__":
    main()
