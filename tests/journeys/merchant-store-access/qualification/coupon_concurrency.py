"""Disposable PostgreSQL qualification for the Promotions/Commerce boundary."""
import subprocess
import time
from pathlib import Path


def verify(container, backend, check):
    base = ["docker", "exec", "-i", container, "psql", "-XqAt", "-v", "ON_ERROR_STOP=1", "-U", "postgres", "-d", "stores"]

    def query(statement):
        return subprocess.run(base + ["-c", statement], capture_output=True, text=True, timeout=15, check=True).stdout.strip()

    def worker(name, statement):
        return subprocess.Popen(
            ["docker", "exec", "-i", "-e", "PGAPPNAME=" + name, container, *base[4:], "-c", statement],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
        )

    def wait_for(predicate):
        deadline = time.monotonic() + 8
        while time.monotonic() < deadline:
            if predicate():
                return
            time.sleep(0.05)
        raise AssertionError("coupon concurrency lock was not observed")

    fixture = Path(backend) / "database/tests/coupon_concurrency_setup.sql"
    subprocess.run(base, input=fixture.read_text(), capture_output=True, text=True, timeout=20, check=True)
    store = int(query("SELECT store_id FROM commerce.orders WHERE id=9831101"))
    redeem = f"SELECT promotions.redeem_order_coupon({store},'LASTUSE',"
    first = worker("coupon-first", f"BEGIN; {redeem}9831101); SELECT pg_sleep(3); COMMIT;")
    second = None
    try:
        wait_for(lambda: query("SELECT count(*) FROM pg_stat_activity WHERE application_name='coupon-first' AND wait_event='PgSleep'") == "1")
        second = worker("coupon-second", f"BEGIN; {redeem}9831102); COMMIT;")
        wait_for(lambda: query("SELECT count(*) FROM pg_stat_activity WHERE application_name='coupon-second' AND wait_event_type='Lock'") == "1")
        a, ae = first.communicate(timeout=10)
        b, be = second.communicate(timeout=10)
        check("last coupon use serializes competing orders", first.returncode == 0 and second.returncode != 0 and "coupon limit reached" in be)
        check("discount and funding captured once", query("SELECT count(*)=1 AND min(discount_minor)=125 AND min(final_total_minor)=875 AND min(funding_source)='merchant' FROM promotions.order_redemptions WHERE order_id IN (9831101,9831102)") == "t")
        check("failed competing order retains original total", query("SELECT total_minor=1000 FROM commerce.orders WHERE id=9831102") == "t")
        cancel = "UPDATE commerce.orders SET status='cancelled' WHERE id=9831101"
        first = worker("coupon-cancel-first", f"BEGIN; {cancel}; SELECT pg_sleep(3); COMMIT;")
        wait_for(lambda: query("SELECT count(*) FROM pg_stat_activity WHERE application_name='coupon-cancel-first' AND wait_event='PgSleep'") == "1")
        second = worker("coupon-cancel-second", f"BEGIN; {cancel}; COMMIT;")
        wait_for(lambda: query("SELECT count(*) FROM pg_stat_activity WHERE application_name='coupon-cancel-second' AND wait_event_type='Lock'") == "1")
        first.communicate(timeout=10)
        second.communicate(timeout=10)
        check("concurrent cancellation restores one use", first.returncode == second.returncode == 0 and query("SELECT redeemed_count=0 FROM promotions.coupons WHERE code='LASTUSE' AND store_id="+str(store)) == "t")
        check("cancelled redemption retains original terms", query("SELECT released_at IS NOT NULL AND discount_minor=125 AND final_total_minor=875 FROM promotions.order_redemptions WHERE order_id=9831101") == "t")
        query(f"{redeem}9831103)")
        check("restored use can be redeemed once", query("SELECT redeemed_count=1 FROM promotions.coupons WHERE code='LASTUSE' AND store_id="+str(store)) == "t" and query("SELECT count(*) FROM promotions.order_redemptions WHERE order_id IN (9831101,9831103)") == "2")
    finally:
        for process in (first, second):
            if process is not None and process.poll() is None:
                process.kill()
                process.communicate()
