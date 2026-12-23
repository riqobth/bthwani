"""Disposable PostgreSQL qualification for the Promotions/Commerce boundary."""
from pathlib import Path
from postgres_concurrency import DisposablePostgres


def verify(container, backend, check):
    db = DisposablePostgres(container)
    query = db.query
    worker = db.worker
    db.fixture(Path(backend) / "database/tests/coupon_concurrency_setup.sql")
    store = int(query("SELECT store_id FROM commerce.orders WHERE id=9831101"))
    redeem = f"SELECT promotions.redeem_order_coupon({store},'LASTUSE',"
    first = worker("coupon-first", f"BEGIN; {redeem}9831101); SELECT pg_sleep(3); COMMIT;")
    second = None
    try:
        db.wait_event("coupon-first", "wait_event='PgSleep'")
        second = worker("coupon-second", f"BEGIN; {redeem}9831102); COMMIT;")
        db.wait_event("coupon-second", "wait_event_type='Lock'")
        a, ae = first.communicate(timeout=10)
        b, be = second.communicate(timeout=10)
        check("last coupon use serializes competing orders", first.returncode == 0 and second.returncode != 0 and "coupon limit reached" in be)
        check("discount and funding captured once", query("SELECT count(*)=1 AND min(discount_minor)=125 AND min(final_total_minor)=875 AND min(funding_source)='merchant' FROM promotions.order_redemptions WHERE order_id IN (9831101,9831102)") == "t")
        check("failed competing order retains original total", query("SELECT total_minor=1000 FROM commerce.orders WHERE id=9831102") == "t")
        cancel = "UPDATE commerce.orders SET status='cancelled' WHERE id=9831101"
        first = worker("coupon-cancel-first", f"BEGIN; {cancel}; SELECT pg_sleep(3); COMMIT;")
        db.wait_event("coupon-cancel-first", "wait_event='PgSleep'")
        second = worker("coupon-cancel-second", f"BEGIN; {cancel}; COMMIT;")
        db.wait_event("coupon-cancel-second", "wait_event_type='Lock'")
        first.communicate(timeout=10)
        second.communicate(timeout=10)
        check("concurrent cancellation restores one use", first.returncode == second.returncode == 0 and query("SELECT redeemed_count=0 FROM promotions.coupons WHERE code='LASTUSE' AND store_id="+str(store)) == "t")
        check("cancelled redemption retains original terms", query("SELECT released_at IS NOT NULL AND discount_minor=125 AND final_total_minor=875 FROM promotions.order_redemptions WHERE order_id=9831101") == "t")
        query(f"{redeem}9831103)")
        check("restored use can be redeemed once", query("SELECT redeemed_count=1 FROM promotions.coupons WHERE code='LASTUSE' AND store_id="+str(store)) == "t" and query("SELECT count(*) FROM promotions.order_redemptions WHERE order_id IN (9831101,9831103)") == "2")
    finally:
        db.close()
