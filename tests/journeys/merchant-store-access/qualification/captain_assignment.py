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
        check("second assignment releases before safety review", db.query(f"{claim}9841102,2,'decline',NULL)") == "3")
        db.query("UPDATE fulfillment.deliveries SET stage='offered',offer_expires_at=clock_timestamp()+interval '5 minutes' WHERE order_id=9841101")
        db.query(f"SELECT fulfillment.upsert_captain_vehicle({cap},'motorcycle','TEST-984','Honda','Blue',0)")
        db.query("SELECT fulfillment.operator_review_vehicle(98414,1,'verified','Synthetic review')")
        op = "'98413000-0000-4000-8000-000000000001'"
        hold = f"SELECT fulfillment.place_vehicle_safety_hold({op},gen_random_uuid(),98414,2,'Brake fault','Repair verified')"
        first = db.worker("hold-first", f"BEGIN; {hold}; SELECT pg_sleep(3); COMMIT;")
        db.wait_event("hold-first", "wait_event='PgSleep'")
        second = db.worker("hold-claim", f"BEGIN; {claim}9841101,3,'claim',NULL); COMMIT;")
        db.wait_event("hold-claim", "wait_event_type='Lock'")
        _, hold_error = first.communicate(timeout=10)
        output, error = second.communicate(timeout=10)
        if first.returncode or second.returncode or output.strip() != "0":
            print("Hold contention diagnostic:", first.returncode, hold_error, second.returncode, output, error, flush=True)
        check("claim waits for safety hold and rejects it", first.returncode == second.returncode == 0 and output.strip() == "0")
        db.query(f"SELECT fulfillment.upsert_captain_vehicle({cap},'motorcycle','TEST-984-B','Honda','Red',2)")
        check("vehicle revision cannot bypass active hold", db.query(f"{claim}9841101,3,'claim',NULL)") == "0" and
              db.query("SELECT count(*) FROM fulfillment.vehicle_safety_holds WHERE captain_person_id=98414 AND released_at IS NULL") == "1")
        hold_id = db.query("SELECT id FROM fulfillment.vehicle_safety_holds WHERE captain_person_id=98414 AND released_at IS NULL")
        stale = db.query(f"""DO $$ BEGIN
          BEGIN
           PERFORM fulfillment.release_vehicle_safety_hold({op},gen_random_uuid(),{hold_id},2,'Repair checked');
           RAISE EXCEPTION 'stale release accepted';
          EXCEPTION WHEN serialization_failure THEN NULL;
          END;
        END $$; SELECT released_at IS NULL FROM fulfillment.vehicle_safety_holds WHERE id={hold_id}""")
        check("stale vehicle revision cannot release hold", stale == "t")
        db.query(f"SELECT fulfillment.release_vehicle_safety_hold({op},gen_random_uuid(),{hold_id},3,'Repair checked')")
        check("authorized release allows new claim", db.query(f"{claim}9841101,3,'claim',NULL)") == "4")

    finally:
        db.close()
