"""Verify the bounded coupon refund against an isolated, disposable PostgreSQL."""
import os
import json
from pathlib import Path
import secrets
import shutil
import subprocess as sp
import tempfile
import time

from merchant_coupon_refund_concurrency import verify


ROOT = Path(__file__).resolve().parents[2]
IMAGE = "postgres@sha256:64c8b0d31e4ab6ea665e8426ea406a94bf52de3c05b3a4a8bf713704eefa9328"
NAME = "bthwani-coupon-refund-" + secrets.token_hex(5)
PASSWORD = secrets.token_hex(24)
CHILDREN = []


def run(*args, env=None, stdin=None, timeout=120):
    result = sp.run(args, env=env, stdin=stdin, capture_output=True, text=True, timeout=timeout, cwd=ROOT)
    if result.returncode:
        raise RuntimeError(f"{args[0]} failed with {result.returncode}\n{result.stderr[-2500:]}")
    return result.stdout.strip()


def sql(query):
    return run("docker", "exec", NAME, "psql", "-XAtq", "-v", "ON_ERROR_STOP=1",
               "-U", "postgres", "-d", "stores", "-c", query)


def writer(query):
    proc = sp.Popen(["docker", "exec", NAME, "psql", "-XAtq", "-v", "ON_ERROR_STOP=1",
                     "-U", "postgres", "-d", "stores", "-c", query],
                    stdout=sp.PIPE, stderr=sp.PIPE, text=True, cwd=ROOT)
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
        time.sleep(0.15)
    raise RuntimeError("Concurrent refund readback timed out")


def sleeping():
    return sql("SELECT count(*) FROM pg_stat_activity WHERE datname='stores' AND pid<>pg_backend_pid() "
               "AND state='active' AND wait_event='PgSleep' AND query LIKE '%pg_sleep%'")


def check(label, condition):
    if not condition:
        raise AssertionError(label)
    print("PASS", label, flush=True)


def historical_refund(binary, env):
    migrations = str(ROOT / "backend/database/migrations")
    print(run(binary, migrations, "up", "281", env=env), flush=True)
    with (ROOT / "backend/database/tests/inspected_wallet_refund.sql").open() as fixture:
        run("docker", "exec", "-i", NAME, "psql", "-Xq", "-v", "ON_ERROR_STOP=1",
            "-v", "refund_concurrency=1", "-U", "postgres", "-d", "stores", stdin=fixture)
    actor = "'19994001-0000-4000-8000-000000000001'"
    item = sql("SELECT item_id FROM commerce.order_items WHERE order_id=19994011")
    version = sql(f"SELECT finance.read_inspected_wallet_refund({actor},19994011,{item})->>'evidenceVersion'")
    if not item.isdigit() or len(version) != 64:
        raise AssertionError("Historical refund fixture is missing")
    command = (f"SELECT finance.refund_inspected_wallet_order({actor},19994011,{item},"
               f"'19994000-0000-4000-8000-000000000099','{version}','full_return_verified')")
    receipt = json.loads(sql(command))
    if receipt.get("status") != "recorded":
        raise AssertionError("Historical refund was not recorded")
    snapshot = ("SELECT jsonb_build_object('receipt',to_jsonb(r),'journal',to_jsonb(j),"
                "'postings',(SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM finance.postings p WHERE p.entry_id=j.id)) "
                "FROM finance.inspected_wallet_refunds r JOIN finance.journal_entries j ON j.id=r.refund_entry_id "
                "WHERE r.order_id=19994011")
    before = sql(snapshot)
    # A legacy rounded-zero coupon previously used the no-coupon evidence
    # version. A recorded receipt stays replayable, while an unrecorded
    # approval must be reviewed again against the captured redemption.
    store = sql("SELECT store_id FROM commerce.orders WHERE id=19994012")
    if not store.isdigit():
        raise AssertionError("Historical coupon Store is missing")
    sql(f"SELECT promotions.create_store_coupon('19994002-0000-4000-8000-000000000001',{store},"
        "'LEGACYZERO','Historical zero','percent_bps',1,NULL,0,NULL,true,NULL,NULL)")
    for order in (19994012, 19994013):
        sql(f"SELECT promotions.redeem_order_coupon({store},'LEGACYZERO',{order})")
    zero_item = sql("SELECT item_id FROM commerce.order_items WHERE order_id=19994012")
    unrecorded_item = sql("SELECT item_id FROM commerce.order_items WHERE order_id=19994013")
    zero_version = sql(f"SELECT finance.read_inspected_wallet_refund({actor},19994012,{zero_item})->>'evidenceVersion'")
    unrecorded_version = sql(f"SELECT finance.read_inspected_wallet_refund({actor},19994013,{unrecorded_item})->>'evidenceVersion'")
    if len(zero_version) != 64 or len(unrecorded_version) != 64:
        raise AssertionError("Historical zero-coupon previews are missing")
    zero_command = (f"SELECT finance.refund_inspected_wallet_order({actor},19994012,{zero_item},"
                    f"'19994000-0000-4000-8000-000000000098','{zero_version}','full_return_verified')")
    zero_receipt = json.loads(sql(zero_command))
    if zero_receipt.get("status") != "recorded":
        raise AssertionError("Historical zero-coupon refund was not recorded")
    print(run(binary, migrations, "up", env=env), flush=True)
    check("Upgrade preserves historical refund receipt, journal and exact replay",
          before == sql(snapshot) and receipt == json.loads(sql(command)))
    stale = sql(f"SELECT finance.refund_inspected_wallet_order({actor},19994013,{unrecorded_item},"
                f"'19994000-0000-4000-8000-000000000097','{unrecorded_version}','full_return_verified')")
    needs_review = sql(f"SELECT finance.read_inspected_wallet_refund({actor},19994013,{unrecorded_item})")
    evidence_version = sql(f"SELECT finance.return_evidence_version(finance.return_evidence_snapshot(19994013,{unrecorded_item}))")
    attestation = json.loads(sql(f"SELECT finance.attest_return_coupon_evidence({actor},19994013,{unrecorded_item},'{evidence_version}',true)"))
    new_version = sql(f"SELECT finance.read_inspected_wallet_refund({actor},19994013,{unrecorded_item})->>'evidenceVersion'")
    check("Legacy zero-coupon receipts replay while unrecorded approvals require review",
          zero_receipt == json.loads(sql(zero_command)) and needs_review == "409"
          and attestation.get("state") == "recorded" and len(new_version) == 64
          and new_version != unrecorded_version and stale == "409")


def main():
    started = time.monotonic()
    go = shutil.which("go")
    if not go:
        raise RuntimeError("The repository Go toolchain must be on PATH")
    owned = False
    with tempfile.TemporaryDirectory(prefix="bthwani-coupon-refund-") as tmp:
        try:
            binary = str(Path(tmp) / "locked-migrate")
            build = sp.run([go, "build", "-o", binary, "."], cwd=ROOT / "tools/locked-migrate",
                           env={**os.environ, "GOTOOLCHAIN": "local", "GOPROXY": "off"},
                           capture_output=True, text=True, timeout=180)
            if build.returncode:
                raise RuntimeError("Locked migrator build failed\n" + build.stderr[-2500:])
            run("docker", "run", "-d", "--name", NAME, "--tmpfs", "/var/lib/postgresql:rw,size=512m",
                "-p", "127.0.0.1::5432", "-e", "POSTGRES_PASSWORD=" + PASSWORD, "-e", "POSTGRES_DB=stores", IMAGE)
            owned = True
            wait(lambda: sp.run(["docker", "exec", NAME, "pg_isready", "-h", "127.0.0.1",
                                 "-U", "postgres", "-d", "stores"], stdout=sp.DEVNULL,
                                stderr=sp.DEVNULL).returncode == 0)
            port = run("docker", "port", NAME, "5432/tcp").split(":")[-1]
            sql("CREATE ROLE scope_runtime LOGIN PASSWORD 'synthetic-only'")
            env = {**os.environ, "BTHWANI_MIGRATION_DSN":
                   f"postgres://postgres:{PASSWORD}@127.0.0.1:{port}/stores?sslmode=disable"}
            historical_refund(binary, env)
            with (ROOT / "backend/database/tests/return_coupon_evidence.sql").open() as fixture:
                run("docker", "exec", "-i", NAME, "psql", "-Xq", "-v", "ON_ERROR_STOP=1",
                    "-U", "postgres", "-d", "stores", stdin=fixture)
            check("Captured coupon projection, attestation and partial denial", True)
            with (ROOT / "backend/database/tests/merchant_coupon_full_refund.sql").open() as fixture:
                run("docker", "exec", "-i", NAME, "psql", "-Xq", "-v", "ON_ERROR_STOP=1",
                    "-U", "postgres", "-d", "stores", stdin=fixture)
            check("Captured merchant coupon full refund and rejected unsupported cases", True)
            with (ROOT / "backend/database/tests/merchant_coupon_full_refund.sql").open() as fixture:
                run("docker", "exec", "-i", NAME, "psql", "-Xq", "-v", "ON_ERROR_STOP=1",
                    "-v", "coupon_refund_concurrency=1", "-U", "postgres", "-d", "stores", stdin=fixture)
            verify(sql, writer, finish, wait, sleeping, check)
            print(f"PASS isolated coupon refund qualification in {time.monotonic()-started:.2f}s", flush=True)
        finally:
            if owned:
                sp.run(["docker", "rm", "-f", "-v", NAME], stdout=sp.DEVNULL, stderr=sp.DEVNULL, timeout=30)
            for proc in CHILDREN:
                if proc.poll() is None:
                    proc.kill()
                    proc.wait()


if __name__ == "__main__":
    main()
