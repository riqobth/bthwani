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

BINARY = Path("tmp/backend")
RECORD = Path("tmp/backend.build.json")
CANDIDATE = Path("tmp/backend-candidate")


def digest(path):
    with path.open("rb") as source:
        return hashlib.file_digest(source, "sha256").hexdigest()


def record_build(binary, record, applied):
    data = {"binary": digest(binary), "schema": hashlib.sha256(applied.read_bytes()).hexdigest()}
    temporary = record.with_suffix(".next")
    temporary.write_text(json.dumps(data))
    temporary.replace(record)


def verified(binary, record, applied):
    try:
        data = json.loads(record.read_text())
        return (data["binary"] == digest(binary)
                and data["schema"] == hashlib.sha256(applied.read_bytes()).hexdigest())
    except (OSError, ValueError, KeyError, TypeError):
        return False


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


def build_candidate(applied):
    try:
        subprocess.run([sys.executable, "-B", "../infra/dev/build.py"], check=True)
        subprocess.run(["go", "build", "-mod=readonly", "-o", str(CANDIDATE), "./cmd/api"], check=True)
        if check_schema() != applied.read_bytes():
            raise RuntimeError("schema changed during API build")
        CANDIDATE.replace(BINARY)
        record_build(BINARY, RECORD, applied)
        return
    except (OSError, subprocess.CalledProcessError, SystemExit, RuntimeError) as error:
        CANDIDATE.unlink(missing_ok=True)
        print(f"API build failed ({type(error).__name__}); see build output.", flush=True)
        if listener_running():
            # Air cancels this command when a newer source change arrives.
            # Returning would make Air stop the healthy process.
            print("Keeping the previous API running until the next edit.", flush=True)
            while True:
                signal.pause()
        raise SystemExit(1) from error


def main():
    applied = Path(os.environ["LIVE_STATE"]) / "applied"
    if sys.argv[1:] == ["build"]:
        build_candidate(applied)
    elif sys.argv[1:] == ["run"]:
        if not verified(BINARY, RECORD, applied):
            raise SystemExit("No verified API build for the applied schema. Fix the build and retry.")
        os.execv(str(BINARY), [str(BINARY)])
    else:
        raise SystemExit("usage: live_api.py build|run")


if __name__ == "__main__":
    main()
