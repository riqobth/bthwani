"""Resolve local development tools and report their availability without installing anything."""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess

OAPI_VERSION = "2.9.0"
_CALLER_PATH = None


def absolute_command(value):
    value = os.path.expanduser(value)
    if os.sep not in value:
        return shutil.which(value) or value
    return os.path.abspath(value)


def project_versions(root):
    go_mod = (root / "backend/go.mod").read_text()
    go = re.search(r"(?m)^go\s+(\S+)", go_mod).group(1)
    pnpm = json.loads((root / "package.json").read_text())["packageManager"].split("@", 1)[1]
    sqlc = (root / "backend/sqlc-version").read_text().strip()
    return go, pnpm, sqlc


def configure(root):
    """Share the launcher's defaults with diagnostics and preserve explicit overrides."""
    global _CALLER_PATH
    _CALLER_PATH = os.environ.get("PATH", "")
    tools = Path.home() / ".local/share/bthwani/toolchain"
    go, pnpm, sqlc = project_versions(root)
    defaults = {
        "GO": f"go{go}/bin/go",
        "PNPM": f"pnpm-native-{pnpm}/pnpm",
        "SQLC": f"sqlc-{sqlc}/sqlc",
        "OAPI": f"oapi-codegen-{OAPI_VERSION}/oapi-codegen",
        "AIR": "air",
    }
    for key, path in defaults.items():
        os.environ.setdefault("BTHWANI_" + key, str(tools / path))
    os.environ["BTHWANI_GO"] = absolute_command(os.environ["BTHWANI_GO"])
    os.environ.setdefault("BTHWANI_GOFMT", str(Path(os.environ["BTHWANI_GO"]).parent / "gofmt"))
    os.environ.setdefault("BTHWANI_TS_OPENAPI", str(root / "packages/api-client/node_modules/.bin/openapi-typescript"))
    os.environ.setdefault("BTHWANI_NODE", shutil.which("node") or
                          shutil.which("node", path=str(Path.home() / ".local/bin")) or "node")
    os.environ.setdefault("BTHWANI_CACHE", str(Path.home() / ".cache/bthwani"))
    for key in ("GO", "GOFMT", "PNPM", "NODE", "SQLC", "OAPI", "TS_OPENAPI", "AIR", "CACHE", "POSTMAN", "BROWSER_COVERAGE_DIR"):
        name = "BTHWANI_" + key
        if os.environ.get(name):
            os.environ[name] = (os.path.abspath(os.path.expanduser(os.environ[name]))
                                if key in ("CACHE", "BROWSER_COVERAGE_DIR") else absolute_command(os.environ[name]))
    # Child scripts may use /usr/bin/env even when the launcher has an absolute tool path.
    paths = [str(Path(os.environ["BTHWANI_" + key]).parent) for key in ("NODE", "GO")
             if os.sep in os.environ["BTHWANI_" + key]
             and executable_status(os.environ["BTHWANI_" + key]) is None]
    os.environ["PATH"] = os.pathsep.join(dict.fromkeys(paths + os.environ.get("PATH", "").split(os.pathsep)))


def executable_status(command):
    path = Path(command)
    if path.is_symlink() and not path.exists():
        return "broken link"
    if os.sep not in command:
        return None if shutil.which(command) else "missing"
    if not path.exists():
        return "missing"
    if not path.is_file() or not os.access(path, os.X_OK):
        return "not executable"
    return None


def shell_companion_status(command, expected_target, search_path):
    found = shutil.which(command, path=search_path)
    if not found:
        return "missing from shell PATH"
    status = executable_status(found)
    if status:
        return status
    found_resolved = Path(found).resolve()
    expected_resolved = Path(expected_target).resolve()
    if found_resolved != expected_resolved:
        return f"shell PATH points to {found_resolved} instead of {expected_resolved}"
    return None


def version_status(command, args, expected=None):
    try:
        result = subprocess.run([command, *args], capture_output=True, text=True, timeout=15,
                                env={**os.environ, "GOTOOLCHAIN": "local", "GOPROXY": "off"})
    except (OSError, subprocess.TimeoutExpired):
        return "version command failed"
    if result.returncode:
        return "version command failed"
    output = (result.stdout + result.stderr).strip()
    if expected and expected not in output.split():
        return f"version mismatch ({output.splitlines()[0][:120] if output else 'no output'})"
    return None


def doctor(root):
    """Check the actual launcher targets. Optional tools never block product development."""
    go_version, pnpm, sqlc = project_versions(root)
    required = {
        "GO": (["version"], "go" + go_version),
        "PNPM": (["--version"], pnpm),
        "NODE": (["--version"], None),
        "SQLC": (["version"], "v" + sqlc),
        "OAPI": (["-version"], "v" + OAPI_VERSION),
        "TS_OPENAPI": (["--version"], None),
        "AIR": (["-v"], None),
    }
    failures = 0
    for key, (args, expected) in required.items():
        command = os.environ["BTHWANI_" + key]
        status = executable_status(command) or version_status(command, args, expected)
        print(f"{'FAIL' if status else 'PASS'} {key}: {status or 'available'} [{command}]")
        failures += bool(status)
        if key == "GO":
            gofmt_cmd = os.environ.get("BTHWANI_GOFMT") or str(Path(command).parent / "gofmt")
            search_path = _CALLER_PATH if _CALLER_PATH is not None else os.environ.get("PATH", "")
            gofmt_status = executable_status(gofmt_cmd) or shell_companion_status("gofmt", gofmt_cmd, search_path)
            print(f"{'FAIL' if gofmt_status else 'PASS'} GOFMT: {gofmt_status or 'available'} [{gofmt_cmd}]")
            failures += bool(gofmt_status)
    for command in ("docker", "gopls", "govulncheck", "specify", "graphify", "k6", "postman",
                    "sonar", "coderabbit", "100x", "21st", "playwright", "maestro", "adb", "scrcpy",
                    "ffmpeg", "ffprobe", "eas", "firebase"):
        status = executable_status(command)
        print(f"OPTIONAL {command}: {status or shutil.which(command)}")
    return 1 if failures else 0
