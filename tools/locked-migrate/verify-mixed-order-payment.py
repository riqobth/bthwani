"""Qualify mixed payment lifecycle in disposable PostgreSQL."""
import argparse
import os
from pathlib import Path
import secrets
import shutil
import subprocess as sp
import tempfile
import time
from mixed_order_payment_concurrency import verify as verify_concurrency



ROOT = Path(__file__).resolve().parents[2]
IMAGE = "postgres@sha256:64c8b0d31e4ab6ea665e8426ea406a94bf52de3c05b3a4a8bf713704eefa9328"
NAME = "bthwani-mixed-payment-" + secrets.token_hex(5)
PASSWORD = secrets.token_hex(24)
CHILDREN = []


def run(*args, env=None, timeout=180):
    p = sp.run(args, cwd=ROOT, env=env, capture_output=True, text=True, timeout=timeout)
    if p.returncode:
        raise RuntimeError(f"{args[0]} failed\n{p.stderr[-3000:]}")
    return p.stdout.strip()


def sql(query):
    return run("docker", "exec", NAME, "psql", "-XAtq", "-v", "ON_ERROR_STOP=1",
               "-U", "postgres", "-d", "stores", "-c", query)


def writer(query):
    p = sp.Popen(["docker", "exec", NAME, "psql", "-XAtq", "-v", "ON_ERROR_STOP=1",
                  "-U", "postgres", "-d", "stores", "-c", query],
                 stdout=sp.PIPE, stderr=sp.PIPE, text=True)
    CHILDREN.append(p)
    return p


def finish(proc):
    out, err = proc.communicate(timeout=60)
    return proc.returncode, out, err


def wait(predicate):
    deadline = time.monotonic() + 30
    while time.monotonic() < deadline:
        if predicate():
            return
        time.sleep(.15)
    raise RuntimeError("Actor lock check timed out")


def sleeping():
    return sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
               "AND state='active' AND wait_event='PgSleep' AND query LIKE '%pg_sleep%'")


def check(label, condition):
    if not condition:
        raise AssertionError(label)
    print("PASS", label, flush=True)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--fixture-only", action="store_true")
    args = parser.parse_args()
    go = shutil.which("go")
    if not go:
        raise RuntimeError("Go toolchain is required")
    owned = False
    with tempfile.TemporaryDirectory(prefix="bthwani-mixed-payment-") as tmp:
        try:
            binary = str(Path(tmp) / "locked-migrate")
            build = sp.run([go, "build", "-o", binary, "."], cwd=ROOT / "tools/locked-migrate",
                           env={**os.environ, "GOTOOLCHAIN": "local", "GOPROXY": "off"},
                           capture_output=True, text=True, timeout=180)
            if build.returncode:
                raise RuntimeError("Migrator build failed\n" + build.stderr[-3000:])
            run("docker", "run", "-d", "--pull=never", "--name", NAME, "--tmpfs",
                "/var/lib/postgresql:rw,size=512m", "-p", "127.0.0.1::5432", "-e",
                "POSTGRES_PASSWORD=" + PASSWORD, "-e", "POSTGRES_DB=stores", IMAGE)
            owned = True
            wait(lambda: sp.run(["docker", "exec", NAME, "pg_isready", "-h", "127.0.0.1", "-U", "postgres",
                                 "-d", "stores"], capture_output=True).returncode == 0)
            port = run("docker", "port", NAME, "5432/tcp").split(":")[-1]
            sql("CREATE ROLE scope_runtime LOGIN")
            run(binary, str(ROOT / "backend/database/migrations"), "up", env={**os.environ,
                "BTHWANI_MIGRATION_DSN": f"postgres://postgres:{PASSWORD}@127.0.0.1:{port}/stores?sslmode=disable"})
            with (ROOT / "backend/database/tests/mixed_order_payment.sql").open() as fixture:
                result = sp.run(["docker", "exec", "-i", NAME, "psql", "-Xq", "-v", "ON_ERROR_STOP=1",
                                 "-U", "postgres", "-d", "stores"], stdin=fixture, capture_output=True, text=True, timeout=30)
            if result.returncode:
                raise RuntimeError("Mixed payment fixture failed\n" + result.stderr[-3000:])
            print("PASS mixed payment lifecycle and permissions", flush=True)
            if not args.fixture_only:
                verify_concurrency(sql, writer, finish, wait, sleeping, check)

        finally:
            if owned:
                sp.run(["docker", "rm", "-f", "-v", NAME], stdout=sp.DEVNULL, stderr=sp.DEVNULL, timeout=30)
            for p in CHILDREN:
                if p.poll() is None:
                    p.terminate()
                    p.communicate(timeout=5)


if __name__ == "__main__":
    main()
