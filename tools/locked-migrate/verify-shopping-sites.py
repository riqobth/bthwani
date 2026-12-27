"""Verify shopping site publication and revocation on disposable PostgreSQL."""
import argparse
import os
from pathlib import Path
import secrets
import shutil
import subprocess as sp
import tempfile
import time

ROOT = Path(__file__).resolve().parents[2]
IMAGE = "postgres@sha256:64c8b0d31e4ab6ea665e8426ea406a94bf52de3c05b3a4a8bf713704eefa9328"


def run(*args, **kwargs):
    result = sp.run(args, capture_output=True, text=True, timeout=180, **kwargs)
    if result.returncode:
        raise RuntimeError(f"{args[0]} failed\n{result.stderr[-3000:]}")
    return result.stdout.strip()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--fixture-only", action="store_true")
    args = parser.parse_args()
    go = shutil.which("go")
    if not go:
        raise RuntimeError("Go toolchain is required")
    name = "bthwani-shopping-sites-" + secrets.token_hex(5)
    password = secrets.token_hex(24)
    owned = False
    children = []

    def sql(query):
        return run("docker", "exec", name, "psql", "-XAtq", "-v", "ON_ERROR_STOP=1",
                   "-U", "postgres", "-d", "stores", "-c", query)

    def writer(query):
        proc = sp.Popen(["docker", "exec", name, "psql", "-XAtq", "-v", "ON_ERROR_STOP=1",
                         "-U", "postgres", "-d", "stores", "-c", query],
                        stdout=sp.PIPE, stderr=sp.PIPE, text=True)
        children.append(proc)
        return proc

    def wait(predicate):
        deadline = time.monotonic() + 30
        while time.monotonic() < deadline:
            if predicate():
                return
            time.sleep(.1)
        raise RuntimeError("Site publication lock check timed out")

    def finish(proc):
        out, err = proc.communicate(timeout=30)
        if proc.returncode:
            raise RuntimeError("Site publication command failed\n" + err[-2000:])
        return out

    with tempfile.TemporaryDirectory(prefix="bthwani-shopping-sites-") as tmp:
        try:
            binary = str(Path(tmp) / "locked-migrate")
            run(go, "build", "-o", binary, ".", cwd=ROOT / "tools/locked-migrate",
                env={**os.environ, "GOTOOLCHAIN": "local", "GOPROXY": "off"})
            run("docker", "run", "-d", "--pull=never", "--name", name, "--tmpfs",
                "/var/lib/postgresql:rw,size=512m", "-p", "127.0.0.1::5432",
                "-e", "POSTGRES_PASSWORD=" + password, "-e", "POSTGRES_DB=stores", IMAGE)
            owned = True
            wait(lambda: sp.run(["docker", "exec", name, "pg_isready", "-h", "127.0.0.1",
                                 "-U", "postgres", "-d", "stores"], capture_output=True).returncode == 0)
            port = run("docker", "port", name, "5432/tcp").split(":")[-1]
            sql("CREATE ROLE scope_runtime LOGIN")
            run(binary, str(ROOT / "backend/database/migrations"), "up",
                env={**os.environ, "BTHWANI_MIGRATION_DSN":
                     f"postgres://postgres:{password}@127.0.0.1:{port}/stores?sslmode=disable"})
            fixture = ROOT / "backend/database/tests/shopping_site_policy.sql"
            with fixture.open() as stream:
                run("docker", "exec", "-i", name, "psql", "-Xq", "-v", "ON_ERROR_STOP=1",
                    "-U", "postgres", "-d", "stores", stdin=stream)
            print("PASS site publication authority, revision, withdrawal and replay", flush=True)
            with (ROOT / "backend/database/tests/shopping_destination_runtime.sql").open() as stream:
                run("docker", "exec", "-i", name, "psql", "-Xq", "-v", "ON_ERROR_STOP=1",
                    "-U", "postgres", "-d", "stores", stdin=stream)
            print("PASS configured host matching and destination recovery", flush=True)
            if not args.fixture_only:
                sql("""INSERT INTO identity.people(id) VALUES(992981);
                    INSERT INTO identity.identity_links(provider_subject,person_id)
                    VALUES('a0000000-0000-4000-8000-000000000981',992981);
                    INSERT INTO operators.operators(id,person_id,state) VALUES(992981,992981,'active');
                    INSERT INTO shopping.site_publishers(person_id) VALUES(992981);""")
                subject = "'a0000000-0000-4000-8000-000000000981'"
                publish = writer(f"""BEGIN; SET LOCAL ROLE scope_runtime;
                    SELECT shopping.save_site({subject},0,'b0000000-0000-4000-8000-000000000981',
                                              NULL,'Synthetic','concurrent.example',true);
                    SELECT pg_sleep(3); COMMIT;""")
                wait(lambda: sql("SELECT count(*) FROM pg_stat_activity WHERE pid<>pg_backend_pid() "
                                 "AND wait_event='PgSleep' AND query LIKE '%concurrent.example%'") == "1")
                revoke = writer("UPDATE shopping.site_publishers SET active=false WHERE person_id=992981")
                wait(lambda: sql("SELECT count(*) FROM pg_stat_activity WHERE pid<>pg_backend_pid() "
                                 "AND wait_event_type='Lock' AND query LIKE '%UPDATE shopping.site_publishers%'") == "1")
                finish(publish)
                finish(revoke)
                result = sql(f"SET ROLE scope_runtime; SELECT shopping.save_site({subject},0,"
                             "'b0000000-0000-4000-8000-000000000982',NULL,'Other','other.example',true) IS NULL")
                if result != "t" or sql("SELECT count(*) FROM shopping.site_revisions WHERE publisher_id=992981") != "1":
                    raise AssertionError("Revocation did not fence site publication")
                print("PASS concurrent publisher revocation fences publication", flush=True)
        finally:
            for proc in children:
                if proc.poll() is None:
                    proc.terminate()
                    proc.communicate(timeout=5)
            if owned:
                sp.run(["docker", "rm", "-f", "-v", name], stdout=sp.DEVNULL, stderr=sp.DEVNULL, timeout=30)


if __name__ == "__main__":
    main()
