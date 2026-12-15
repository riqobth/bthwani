"""Bind coverage reports to their actual checkout and producing CI job.

No cross-run acceptance is authorized by this manifest alone.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess

REPORTS = {
    "backend": ("go-unit.out", "gateway.out", "python.xml"),
    "database": ("go-migrate.out",),
}


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def git(*args):
    return subprocess.check_output(["git", *args], text=True).strip()


def identity():
    commit = git("rev-parse", "HEAD")
    if commit != os.environ["GITHUB_SHA"]:
        raise ValueError("Checkout differs from the workflow's tested commit")
    return {
        "repository": os.environ["GITHUB_REPOSITORY"],
        "run": os.environ["GITHUB_RUN_ID"],
        "event": os.environ["GITHUB_EVENT_NAME"],
        "commit": commit,
        "tree": git("rev-parse", "HEAD^{tree}"),
        "workflow": sha256(Path(".github/workflows/product.yml")),
    }


def report_digests(directory, job):
    result = {}
    for name in REPORTS[job]:
        report = directory / name
        if not report.is_file() or not report.stat().st_size:
            raise ValueError("Missing or empty report: " + name)
        result[name] = sha256(report)
    return result


def create(directory, job, source, attempt, environment):
    if not attempt.isdecimal() or int(attempt) < 1:
        raise ValueError("Invalid run attempt")
    return {
        "version": 1, "job": job, **source,
        "attempt": int(attempt), "environment": environment,
        "reports": report_digests(directory, job),
    }


def verify(directory, job, source, attempt):
    manifest = json.loads((directory / (job + "-origin.json")).read_text())
    if manifest.get("version") != 1 or manifest.get("job") != job:
        raise ValueError("Wrong coverage origin version/job")
    for name, expected in source.items():
        if manifest.get(name) != expected:
            raise ValueError("Mismatched coverage origin: " + name)
    produced = manifest.get("attempt")
    if type(produced) is not int or not 1 <= produced <= int(attempt):
        raise ValueError("Invalid coverage origin attempt")
    if manifest.get("reports") != report_digests(directory, job):
        raise ValueError("Coverage report contents differ from origin")
    return manifest


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=("record", "verify"))
    parser.add_argument("job", choices=REPORTS)
    parser.add_argument("--directory", type=Path, default=Path("coverage"))
    args = parser.parse_args()
    directory = args.directory
    source = identity()
    attempt = os.environ["GITHUB_RUN_ATTEMPT"]
    if args.action == "record":
        # Record actual observed producer environment. Unknown values cannot
        # qualify later cross-run reuse; same-run checks keep native semantics.
        environment = {name: os.environ.get(name, "") for name in
                       ("RUNNER_OS", "RUNNER_ARCH", "ImageOS", "ImageVersion")}
        environment["go"] = subprocess.check_output(
            ["go", "env", "GOVERSION"], text=True).strip()
        environment["python"] = subprocess.check_output(
            ["python3", "--version"], text=True).strip()
        if args.job == "database":
            environment["docker"] = subprocess.check_output(
                ["docker", "version", "--format", "{{.Server.Version}}"],
                text=True).strip()
        manifest = create(directory, args.job, source, attempt, environment)
        (directory / (args.job + "-origin.json")).write_text(
            json.dumps(manifest, sort_keys=True, indent=2) + "\n")
    else:
        verify(directory, args.job, source, attempt)
    print("PASS exact coverage origin:", args.job, args.action)


if __name__ == "__main__":
    main()
