"""Collect and verify coverage from the current CI checkout and workflow run."""
import argparse
import concurrent.futures
from functools import cache
import hashlib
import json
import os
from pathlib import Path
import re
import shlex
import subprocess

ROOT = Path(__file__).resolve().parents[1]
COVERAGE = Path(os.environ.get("BTHWANI_COVERAGE_DIR", ROOT / "coverage")).resolve()


def revision():
    return subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


@cache
def valid_source(name):
    path = Path(name)
    resolved = (ROOT / path).resolve()
    return not path.is_absolute() and ".." not in path.parts and resolved.is_relative_to(ROOT) and resolved.is_file()


def frontend_reports():
    return {f"{path.parent.parent.name}-{path.parent.name}.lcov": path
            for base in ("apps", "packages") for path in (ROOT / base).glob("*/package.json")
            if "check:unit" in json.loads(path.read_text()).get("scripts", {})}


def record(kind, paths):
    if not paths or any(not path.is_file() or not path.stat().st_size for path in paths):
        raise ValueError("Missing or empty coverage report")
    data = {"revision": revision(), "run": os.environ.get("GITHUB_RUN_ID", "local"),
            "reports": {path.name: digest(path) for path in paths}}
    (COVERAGE / f"{kind}-origin.json").write_text(json.dumps(data, sort_keys=True))


def verify(kind):
    data = json.loads((COVERAGE / f"{kind}-origin.json").read_text())
    if data["revision"] != revision() or data["run"] != os.environ.get("GITHUB_RUN_ID", "local"):
        raise ValueError("Coverage belongs to a different revision or workflow run")
    expected_names = {"go.out"} if kind == "backend" else set(frontend_reports())
    if not expected_names or set(data["reports"]) != expected_names:
        raise ValueError("Coverage report set does not match the expected owners")
    for name, expected in data["reports"].items():
        path = COVERAGE / name
        if not path.is_file() or not path.stat().st_size or digest(path) != expected:
            raise ValueError("Coverage report integrity mismatch")
        lines = path.read_text().splitlines()
        if kind == "backend":
            if not lines or lines[0] != "mode: atomic" or len(lines) < 2 or not all(
                re.fullmatch(r"backend/.+\.go:\d+\.\d+,\d+\.\d+ \d+ \d+", line)
                and valid_source(line.split(":", 1)[0])
                for line in lines[1:]
            ):
                raise ValueError("Invalid Go coverage profile")
        else:
            sources = [line[3:] for line in lines if line.startswith("SF:")]
            if not sources or not all(valid_source(source) for source in sources) or lines.count("end_of_record") != len(sources):
                raise ValueError("Invalid LCOV report")


def frontend():
    manifests = frontend_reports()
    if not manifests:
        raise ValueError("No frontend unit test owners found")

    def run(entry):
        name, manifest = entry
        command = shlex.split(json.loads(manifest.read_text())["scripts"]["check:unit"])
        if command[0] != "node" or "--test" not in command:
            raise ValueError(f"Unsupported unit test command: {manifest}")
        report = COVERAGE / name
        index = command.index("--test") + 1
        command[index:index] = ["--experimental-test-coverage", "--test-reporter=lcov",
                                f"--test-reporter-destination={report}"]
        subprocess.run(command, cwd=manifest.parent, check=True)
        content = report.read_text()
        lines = []
        for line in content.splitlines(keepends=True):
            if line.startswith("SF:"):
                source = (manifest.parent / line[3:].strip()).resolve()
                if not source.is_relative_to(ROOT) or not source.is_file():
                    raise ValueError(f"Invalid coverage source: {source}")
                line = "SF:" + source.relative_to(ROOT).as_posix() + "\n"
            lines.append(line)
        if not any(line.startswith("SF:") for line in lines):
            raise ValueError(f"No source records in {report}")
        report.write_text("".join(lines))
        return report

    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        reports = list(pool.map(run, sorted(manifests.items())))
    record("frontend", reports)


def backend():
    source = COVERAGE / "go.out"
    prefix = "github.com/riqobth/bthwani/backend/"
    lines = source.read_text().splitlines(keepends=True)
    if not lines or lines[0].strip() != "mode: atomic":
        raise ValueError("Expected atomic Go coverage")
    normalized = [lines[0]]
    for line in lines[1:]:
        if not line.startswith(prefix):
            raise ValueError("Unexpected Go coverage source")
        normalized.append("backend/" + line[len(prefix):])
    if len(normalized) < 2:
        raise ValueError("Empty Go coverage")
    source.write_text("".join(normalized))
    record("backend", [source])


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("operation", choices=("frontend", "backend", "verify"))
    parser.add_argument("kind", nargs="?", choices=("frontend", "backend"))
    args = parser.parse_args()
    COVERAGE.mkdir(parents=True, exist_ok=True)
    if args.operation == "verify":
        if not args.kind:
            parser.error("verify requires a coverage kind")
        verify(args.kind)
    elif args.operation == "frontend":
        frontend()
    else:
        backend()
