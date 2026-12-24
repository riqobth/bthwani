"""Qualify measured checkout, stock and refund evidence in disposable PostgreSQL."""
import argparse
import os
from pathlib import Path
import secrets
import shutil
import subprocess as sp
import tempfile
import time

from measured_order_concurrency import verify as verify_concurrency

ROOT = Path(__file__).resolve().parents[2]
IMAGE = "postgres@sha256:64c8b0d31e4ab6ea665e8426ea406a94bf52de3c05b3a4a8bf713704eefa9328"
NAME = "bthwani-measured-order-" + secrets.token_hex(5)
PASSWORD = secrets.token_hex(24)
CHILDREN = []


def run(*args, env=None, stdin=None, timeout=180):
    result = sp.run(args, cwd=ROOT, env=env, stdin=stdin, capture_output=True, text=True, timeout=timeout)
    if result.returncode:
        raise RuntimeError(f"{args[0]} failed with {result.returncode}\n{result.stderr[-3000:]}")
    return result.stdout.strip()


def sql(query):
    return run("docker", "exec", NAME, "psql", "-XAtq", "-v", "ON_ERROR_STOP=1",
               "-U", "postgres", "-d", "stores", "-c", query)


def writer(query):
    proc = sp.Popen(["docker", "exec", NAME, "psql", "-XAtq", "-v", "ON_ERROR_STOP=1",
                     "-U", "postgres", "-d", "stores", "-c", query],
                    cwd=ROOT, stdout=sp.PIPE, stderr=sp.PIPE, text=True)
    CHILDREN.append(proc)
    return proc


def finish(proc):
    out, err = proc.communicate(timeout=60)
    return proc.returncode, out, err


def wait(predicate):
    deadline = time.monotonic() + 30
    while time.monotonic() < deadline:
        if predicate():
            return
        time.sleep(.15)
    raise RuntimeError("Measured order concurrency check timed out")


def sleeping():
    return sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
               "AND state='active' AND wait_event='PgSleep' AND query LIKE '%pg_sleep%'")


def check(label, condition):
    if not condition:
        raise AssertionError(label)
    print("PASS", label, flush=True)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--fixture-only", action="store_true", help="omit concurrent sessions")
    args = parser.parse_args()
    go = shutil.which("go")
    if not go:
        raise RuntimeError("Go toolchain is required")
    owned = False
    with tempfile.TemporaryDirectory(prefix="bthwani-measured-order-") as tmp:
        try:
            binary = str(Path(tmp) / "locked-migrate")
            build = sp.run([go, "build", "-o", binary, "."], cwd=ROOT / "tools/locked-migrate",
                           env={**os.environ, "GOTOOLCHAIN": "local", "GOPROXY": "off"},
                           capture_output=True, text=True, timeout=180)
            if build.returncode:
                raise RuntimeError("Locked migrator build failed\n" + build.stderr[-2500:])
            run("docker", "run", "-d", "--pull=never", "--name", NAME, "--tmpfs",
                "/var/lib/postgresql:rw,size=512m", "-p", "127.0.0.1::5432", "-e",
                "POSTGRES_PASSWORD=" + PASSWORD, "-e", "POSTGRES_DB=stores", IMAGE)
            owned = True
            wait(lambda: sp.run(["docker", "exec", NAME, "pg_isready", "-h", "127.0.0.1",
                                  "-U", "postgres", "-d", "stores"],
                                 stdout=sp.DEVNULL, stderr=sp.DEVNULL).returncode == 0)
            port = run("docker", "port", NAME, "5432/tcp").split(":")[-1]
            sql("CREATE ROLE scope_runtime LOGIN PASSWORD 'synthetic-only'")
            env = {**os.environ, "BTHWANI_MIGRATION_DSN":
                   f"postgres://postgres:{PASSWORD}@127.0.0.1:{port}/stores?sslmode=disable"}
            run(binary, str(ROOT / "backend/database/migrations"), "up", "287", env=env)
            for fixture_name in ("measured_sale_quantities.sql", "measured_sale_lifecycle.sql"):
                with (ROOT / "backend/database/tests" / fixture_name).open() as fixture:
                    run("docker", "exec", "-i", NAME, "psql", "-Xq", "-v", "ON_ERROR_STOP=1",
                        "-U", "postgres", "-d", "stores", stdin=fixture)
                check(fixture_name, True)
            if not args.fixture_only:
                verify_concurrency(sql, writer, finish, wait, sleeping, check)
        finally:
            for proc in CHILDREN:
                if proc.poll() is None:
                    proc.kill()
                    proc.wait()
            if owned:
                sp.run(["docker", "rm", "-f", "-v", NAME], stdout=sp.DEVNULL, stderr=sp.DEVNULL, timeout=30)


if __name__ == "__main__":
    main()
