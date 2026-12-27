"""Build and verify the local development executables before reusing them."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile


def file_digest(path):
    with Path(path).open("rb") as source:
        return hashlib.file_digest(source, "sha256").hexdigest()


def artifact_identity(path):
    """Identify the file a running process or bind mount must use."""
    path = Path(path)
    stat = path.stat()
    identity = f"{stat.st_dev}:{stat.st_ino}:{file_digest(path)}"
    return hashlib.sha256(identity.encode()).digest()


def input_digest(source_paths, command, cwd):
    inputs = {
        "sources": [(str(path), file_digest(path)) for path in sorted(map(Path, source_paths))],
        "command": list(map(str, command)),
        "cwd": str(Path(cwd or Path.cwd()).resolve()),
        "toolchain": os.environ.get("BTHWANI_GO"),
        "flags": {key: os.environ.get(key) for key in ("GOFLAGS", "GOOS", "GOARCH", "CGO_ENABLED")},
    }
    return hashlib.sha256(json.dumps(inputs, sort_keys=True).encode()).hexdigest()


def build_if_changed(state, target_name, source_paths, command, cwd=None):
    """Publish a complete build only if its inputs stayed unchanged."""
    state = Path(state)
    if callable(source_paths):
        sources = source_paths
    else:
        fixed_paths = tuple(source_paths)
        sources = lambda: fixed_paths
    expected = input_digest(sources(), command, cwd)
    binary = state / target_name
    record = state / (target_name + ".hash")
    try:
        previous = json.loads(record.read_text())
        if previous == {"inputs": expected, "binary": file_digest(binary)}:
            return False
    except (OSError, ValueError, TypeError):
        pass

    if "{output}" not in command:
        raise ValueError("Build command must specify {output}")
    with tempfile.TemporaryDirectory(prefix=".build-", dir=state) as temporary:
        output = Path(temporary) / target_name
        subprocess.run([str(output) if part == "{output}" else str(part) for part in command],
                       cwd=cwd, check=True)
        binary_hash = file_digest(output)
        if input_digest(sources(), command, cwd) != expected:
            raise RuntimeError("Build inputs changed during compilation. Retry ./dev live up.")
        metadata = Path(temporary) / "record"
        metadata.write_text(json.dumps({"inputs": expected, "binary": binary_hash}) + "\n")
        output.replace(binary)
        metadata.replace(record)
    return True
