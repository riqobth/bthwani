"""Qualify order-payment terms and recovery against disposable PostgreSQL."""
import argparse
import os
from pathlib import Path
import secrets
import shutil
import subprocess as sp
import tempfile
import time

from order_payment_terms_concurrency import verify as verify_concurrency

ROOT = Path(__file__).resolve().parents[2]
IMAGE = "postgres@sha256:64c8b0d31e4ab6ea665e8426ea406a94bf52de3c05b3a4a8bf713704eefa9328"
NAME = "bthwani-payment-terms-" + secrets.token_hex(5)
PASSWORD = secrets.token_hex(24)
CHILDREN = []


def run(*args, env=None, stdin=None, timeout=180):
    p = sp.run(args, cwd=ROOT, env=env, stdin=stdin, capture_output=True, text=True, timeout=timeout)
    if p.returncode:
        raise RuntimeError(f"{args[0]} failed with {p.returncode}\n{p.stderr[-3000:]}")
    return p.stdout.strip()


def sql(query):
    return run("docker", "exec", NAME, "psql", "-XAtq", "-v", "ON_ERROR_STOP=1",
               "-U", "postgres", "-d", "stores", "-c", query)


def writer(query):
    p = sp.Popen(["docker", "exec", NAME, "psql", "-XAtq", "-v", "ON_ERROR_STOP=1",
                  "-U", "postgres", "-d", "stores", "-c", query],
                 cwd=ROOT, stdout=sp.PIPE, stderr=sp.PIPE, text=True)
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
    raise RuntimeError("Payment concurrency check timed out")


def sleeping():
    return sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
               "AND state='active' AND wait_event='PgSleep' AND query LIKE '%pg_sleep%'")


def check(label, condition):
    if not condition:
        raise AssertionError(label)
    print("PASS", label, flush=True)


def legacy_fixture():
    sql("""BEGIN;
      INSERT INTO identity.people VALUES (19998601),(19998602),(19998603);
      INSERT INTO identity.identity_links VALUES
       ('19998601-0000-4000-8000-000000000001',19998601),
       ('19998602-0000-4000-8000-000000000002',19998602),
       ('19998603-0000-4000-8000-000000000003',19998603);
      INSERT INTO operators.operators VALUES (19998603,19998603,'active');
      INSERT INTO merchants.merchants VALUES (19998602,19998602,'active');
      DO $$ DECLARE c bigint; a bigint; s bigint; i bigint; o bigint;
      BEGIN
       c:=geography.create_city('19998603-0000-4000-8000-000000000003','YE','Legacy payment city');
       a:=geography.create_service_area('19998603-0000-4000-8000-000000000003',c,'Legacy payment area');
       s:=merchants.create_draft('19998602-0000-4000-8000-000000000002',gen_random_uuid(),'Legacy payment store');
       PERFORM merchants.save_draft('19998602-0000-4000-8000-000000000002',s,1,'Legacy payment store','City','Street','Food','submitted');
       PERFORM merchants.review_submission('19998603-0000-4000-8000-000000000003',s,2,'publish','');
       PERFORM merchants.set_store_availability('19998602-0000-4000-8000-000000000002',s,1,true,'',true,true,next_service_area_ids=>ARRAY[a]);
       i:=catalog.create_item('19998602-0000-4000-8000-000000000002',s,gen_random_uuid(),'Legacy item','piece',100,'YER',5,true);
       PERFORM finance.credit_customer_wallet('19998603-0000-4000-8000-000000000003',19998601,gen_random_uuid(),500,'YER');
       o:=commerce.create_order_with_tender('19998601-0000-4000-8000-000000000001',s,
           '19998600-0000-4000-8000-000000000001',ARRAY[i]::bigint[],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet');
       IF o<1 OR finance.hold_order_payment('19998601-0000-4000-8000-000000000001',o,gen_random_uuid())<1
       THEN RAISE EXCEPTION 'Legacy hold missing'; END IF;
      END $$;
      COMMIT;""")


def legacy_snapshot():
    return sql("""SELECT jsonb_build_object('order',to_jsonb(o),'hold',to_jsonb(h),
      'postings',(SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM finance.postings p WHERE p.entry_id=h.id))
      FROM commerce.orders o JOIN finance.journal_entries h ON h.idempotency_key='order_hold:'||o.id::text
      WHERE o.request_id='19998600-0000-4000-8000-000000000001'""")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--fixture-only", action="store_true", help="omit concurrent sessions")
    args = parser.parse_args()
    go = shutil.which("go")
    if not go:
        raise RuntimeError("Go toolchain is required")
    owned = False
    with tempfile.TemporaryDirectory(prefix="bthwani-payment-terms-") as tmp:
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
            migration = str(ROOT / "backend/database/migrations")
            run(binary, migration, "up", "284", env=env)
            legacy_fixture()
            before = legacy_snapshot()
            check("Historical hold exists before upgrade", bool(before) and before.startswith("{"))
            run(binary, migration, "up", "285", env=env)
            check("Upgrade preserves historical order and ledger evidence", before == legacy_snapshot())
            order = sql("SELECT id FROM commerce.orders WHERE request_id='19998600-0000-4000-8000-000000000001'")
            actor = "'19998601-0000-4000-8000-000000000001'"
            key = "'19998600-0000-4000-8000-000000000099'"
            check("Legacy hold remains unbound after upgrade",
                  sql(f"SELECT finance.read_order_payment_attempt({actor},{order},{key})->>'state'") == "absent" and
                  sql(f"SELECT finance.hold_order_payment_fenced({actor},{order},{key},1,100,'YER')") == "-1" and
                  int(sql(f"SELECT finance.read_active_order_payment({actor},{order},{key})")) > 0)
            with (ROOT / "backend/database/tests/order_payment_terms_fence.sql").open() as fixture:
                run("docker", "exec", "-i", NAME, "psql", "-Xq", "-v", "ON_ERROR_STOP=1",
                    "-U", "postgres", "-d", "stores", stdin=fixture)
            check("Fenced payment validation, replay, authorization and privileges", True)
            if not args.fixture_only:
                verify_concurrency(sql, writer, finish, wait, sleeping, check)
        finally:
            if owned:
                sp.run(["docker", "rm", "-f", "-v", NAME], stdout=sp.DEVNULL, stderr=sp.DEVNULL, timeout=30)
            for p in CHILDREN:
                if p.poll() is None:
                    p.kill()
                    p.wait()


if __name__ == "__main__":
    main()
