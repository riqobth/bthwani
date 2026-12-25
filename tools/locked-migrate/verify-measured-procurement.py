"""Qualify shopping custody and finance evidence on disposable PostgreSQL."""
import argparse
import os
from pathlib import Path
import secrets
import shutil
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[2]
IMAGE = "postgres@sha256:64c8b0d31e4ab6ea665e8426ea406a94bf52de3c05b3a4a8bf713704eefa9328"


def run(*args, **kwargs):
    result = subprocess.run(args, capture_output=True, text=True, timeout=180, **kwargs)
    if result.returncode:
        raise RuntimeError(f"{args[0]} failed\n{result.stderr[-3000:]}")
    return result.stdout.strip()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--migrations", type=Path, default=ROOT / "backend/database/migrations")
    migrations = parser.parse_args().migrations.resolve()
    go = shutil.which("go")
    if not go:
        raise RuntimeError("Go toolchain is required")
    name = "bthwani-measured-procurement-" + secrets.token_hex(5)
    password = secrets.token_hex(24)
    owned = False
    with tempfile.TemporaryDirectory(prefix="bthwani-measured-procurement-") as tmp:
        binary = str(Path(tmp) / "locked-migrate")
        run(go, "build", "-o", binary, ".", cwd=ROOT / "tools/locked-migrate",
            env={**os.environ, "GOTOOLCHAIN": "local", "GOPROXY": "off"})
        try:
            run("docker", "run", "-d", "--pull=never", "--name", name, "--tmpfs",
                "/var/lib/postgresql:rw,size=512m", "-p", "127.0.0.1::5432",
                "-e", "POSTGRES_PASSWORD=" + password, "-e", "POSTGRES_DB=stores", IMAGE)
            owned = True
            deadline = time.monotonic() + 30
            while subprocess.run(["docker", "exec", name, "pg_isready", "-h", "127.0.0.1",
                                  "-U", "postgres", "-d", "stores"], capture_output=True).returncode:
                if time.monotonic() >= deadline:
                    raise RuntimeError("PostgreSQL did not start")
                time.sleep(0.2)
            port = run("docker", "port", name, "5432/tcp").split(":")[-1]
            run("docker", "exec", name, "psql", "-Xq", "-v", "ON_ERROR_STOP=1", "-U", "postgres",
                "-d", "stores", "-c", "CREATE ROLE scope_runtime LOGIN")
            run(binary, str(migrations), "up", cwd=ROOT,
                env={**os.environ, "BTHWANI_MIGRATION_DSN":
                     f"postgres://postgres:{password}@127.0.0.1:{port}/stores?sslmode=disable"})
            with (ROOT / "backend/database/tests/measured_procurement.sql").open() as fixture:
                run("docker", "exec", "-i", name, "psql", "-Xq", "-v", "ON_ERROR_STOP=1",
                    "-U", "postgres", "-d", "stores", stdin=fixture)
            print("PASS measured purchase, receipt, lot, cancellation and authorization")
        finally:
            if owned:
                subprocess.run(["docker", "rm", "--force", "--volumes", name],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=30)


if __name__ == "__main__":
    main()
