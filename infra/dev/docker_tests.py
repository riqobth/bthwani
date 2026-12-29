"""Leased, disposable Docker databases for local verification."""
from contextlib import contextmanager
import fcntl
import hashlib
import os
from pathlib import Path
import re
import subprocess
import uuid

ROOT = Path(__file__).resolve().parents[2]
CHECKOUT = hashlib.sha256(bytes(ROOT)).hexdigest()[:12]
OWNER_LABEL = "io.bthwani.dev.test-checkout"
LEASE_LABEL = "io.bthwani.dev.test-lease"
LEASE = re.compile(r"[0-9a-f]{32}")


def lease_directory():
    return Path.home() / ".local/state/bthwani" / CHECKOUT / "docker-tests"


def docker(*args, **kwargs):
    return subprocess.run(["docker", *args], check=True, capture_output=True, text=True,
                          timeout=120, **kwargs).stdout.strip()


@contextmanager
def registry():
    directory = lease_directory()
    directory.mkdir(parents=True, exist_ok=True, mode=0o700)
    with (directory / "registry.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        yield directory


@contextmanager
def register_lease(lease):
    if not LEASE.fullmatch(lease):
        raise ValueError("Invalid Docker test lease")
    with registry() as directory:
        lock = (directory / (lease + ".lock")).open("x")
        fcntl.flock(lock, fcntl.LOCK_EX)
    try:
        yield
    finally:
        lock.close()


def containers(lease=None):
    args = ["ps", "--all", "--filter", "label=" + OWNER_LABEL + "=" + CHECKOUT]
    if lease:
        args += ["--filter", "label=" + LEASE_LABEL + "=" + lease]
    args += ["--format", '{{.ID}} {{.Label "' + LEASE_LABEL + '"}}']
    result = {}
    for line in docker(*args).splitlines():
        fields = line.split()
        if len(fields) == 2 and LEASE.fullmatch(fields[1]):
            result.setdefault(fields[1], []).append(fields[0])
    return result


def remove_containers(ids):
    if ids:
        docker("rm", "--force", "--volumes", *ids)


def reap():
    """Remove only this checkout's test containers whose process lost its lease."""
    removed = 0
    with registry() as directory:
        found = containers()
        leases = set(found) | {p.stem for p in directory.glob("*.lock") if LEASE.fullmatch(p.stem)}
        for lease in sorted(leases):
            path = directory / (lease + ".lock")
            with path.open("a") as lock:
                try:
                    fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
                except BlockingIOError:
                    continue
                ids = found.get(lease, [])
                remove_containers(ids)
                removed += len(ids)
                path.unlink()
    return removed


@contextmanager
def disposable_postgres(image, password, purpose):
    if purpose not in ("db-check", "market-check"):
        raise ValueError("Unknown Docker test purpose")
    reap()
    lease = uuid.uuid4().hex
    name = "bthwani-" + purpose + "-" + lease
    with register_lease(lease):
        try:
            docker("run", "--detach", "--rm", "--name", name,
                   "--label", OWNER_LABEL + "=" + CHECKOUT, "--label", LEASE_LABEL + "=" + lease,
                   "--tmpfs", "/var/lib/postgresql", "--publish", "127.0.0.1::5432",
                   "--env", "POSTGRES_DB=stores", "--env", "POSTGRES_PASSWORD", image,
                   env={**os.environ, "POSTGRES_PASSWORD": password})
            yield name
        finally:
            with registry() as directory:
                remove_containers(containers(lease).get(lease, []))
                (directory / (lease + ".lock")).unlink(missing_ok=True)
