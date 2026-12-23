from pathlib import Path
from postgres_concurrency import DisposablePostgres


def verify(container, backend, check):
    db = DisposablePostgres(container)
    cap = "'98414000-0000-4000-8000-000000000001'"
    try:
        db.fixture(Path(backend) / "database/tests/captain_assignment_setup.sql")
        claim = f"SELECT fulfillment.transition({cap},"
        first = db.worker("claim-first", f"BEGIN; {claim}9841101,1,'claim',NULL); SELECT pg_sleep(3); COMMIT;")
        db.wait_event("claim-first", "wait_event='PgSleep'")
        second = db.worker("claim-second", f"BEGIN; {claim}9841102,1,'claim',NULL); COMMIT;")
        db.wait_event("claim-second", "wait_event_type='Lock'")
        first_output, first_error = first.communicate(timeout=10)
        second_output, second_error = second.communicate(timeout=10)
        check("competing Captain claims serialize", first.returncode == second.returncode == 0 and first_output.strip() == "2" and second_output.strip() == "-1")
        check("losing offer remains unassigned", db.query("SELECT stage='offered' AND captain_id IS NULL FROM fulfillment.deliveries WHERE order_id=9841102") == "t")
        check("one active assignment and one claim event", db.query("SELECT count(*) FROM fulfillment.deliveries WHERE captain_id=98414 AND stage IN ('assigned','authorized','picked_up')") == "1" and
              db.query("SELECT count(*) FROM fulfillment.events WHERE order_id IN (9841101,9841102) AND action='claim'") == "1")
        check("decline releases assignment", db.query(f"{claim}9841101,2,'decline',NULL)") == "3")
        check("released Captain can claim next offer", db.query(f"{claim}9841102,1,'claim',NULL)") == "2")
        bypass = db.query("""DO $$ BEGIN
          BEGIN
            UPDATE fulfillment.deliveries SET stage='assigned',captain_id=98414 WHERE order_id=9841101;
            RAISE EXCEPTION 'duplicate assignment accepted';
          EXCEPTION WHEN unique_violation THEN NULL;
          END;
        END $$; SELECT stage='withdrawn' FROM fulfillment.deliveries WHERE order_id=9841101""")
        check("assignment index rejects bypass", bypass == "t")
    finally:
        db.close()
