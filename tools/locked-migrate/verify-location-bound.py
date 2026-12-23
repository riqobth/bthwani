"""Qualify location revocation limits in a disposable PostgreSQL instance."""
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


def run(args, **kwargs):
    return subprocess.run(args, check=True, text=True, **kwargs)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--mutate", action="store_true")
    mutate = parser.parse_args().mutate
    name = "bthwani-location-bound-" + secrets.token_hex(5)
    password = secrets.token_hex(24)
    with tempfile.TemporaryDirectory(prefix="bthwani-location-bound-") as tmp:
        migrations = ROOT / "backend/database/migrations"
        if mutate:
            migrations = Path(tmp) / "migrations"
            shutil.copytree(ROOT / "backend/database/migrations", migrations)
            file = migrations / "00205_location_revocation_bound.sql"
            source = file.read_text()
            assert source.count(")>=128") == 3
            file.write_text(source.replace(")>=128", ")>=999999"))
        try:
            run(["docker", "run", "-d", "--name", name, "-p", "127.0.0.1::5432",
                 "-e", "POSTGRES_PASSWORD=" + password, "-e", "POSTGRES_DB=stores", IMAGE],
                stdout=subprocess.DEVNULL)
            for _ in range(120):
                ready = subprocess.run(["docker", "exec", name, "pg_isready", "-h", "127.0.0.1",
                                        "-U", "postgres", "-d", "stores"],
                                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                if ready.returncode == 0:
                    break
                time.sleep(0.5)
            else:
                raise RuntimeError("PostgreSQL did not start")
            port = subprocess.check_output(["docker", "port", name, "5432/tcp"], text=True).strip().split(":")[-1]
            run(["docker", "exec", name, "psql", "-U", "postgres", "-d", "stores", "-c",
                 "CREATE ROLE scope_runtime LOGIN"], stdout=subprocess.DEVNULL)
            run([str(ROOT / "tools/locked-migrate/locked-migrate"), str(migrations), "up"],
                env={**os.environ, "BTHWANI_MIGRATION_DSN":
                     f"postgres://postgres:{password}@127.0.0.1:{port}/stores?sslmode=disable"},
                stdout=subprocess.DEVNULL)
            with (ROOT / "backend/database/tests/location_revocation_bound.sql").open() as fixture:
                result = subprocess.run(["docker", "exec", "-i", name, "psql", "-Xq", "-v",
                                         "ON_ERROR_STOP=1", "-U", "postgres", "-d", "stores"],
                                        stdin=fixture, capture_output=True, text=True, timeout=30)
            if mutate:
                if result.returncode == 0 or "assertion failed" not in result.stderr:
                    raise RuntimeError("Seeded defect was not detected")
                print("FAIL  location-revocation-bound. Seeded removal failed PostgreSQL assertion (exit 3)")
            elif result.returncode:
                raise RuntimeError(result.stderr)
            else:
                print("PASS location revocation bound and active-session preservation")
        finally:
            subprocess.run(["docker", "rm", "--force", "--volumes", name],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


if __name__ == "__main__":
    main()
