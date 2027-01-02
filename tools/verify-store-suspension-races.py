"""Verify Store suspension behavior and serialized checkout on an isolated database."""
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import time

ROOT = Path(__file__).resolve().parents[1]
OP = "'00000000-0000-4000-8000-000000929003'"
CUSTOMER = "'00000000-0000-4000-8000-000000929001'"


def verify(execute, database):
    clone = "store_suspension_race"
    execute(f"CREATE DATABASE {clone} TEMPLATE {database};", database)
    try:
        query = lambda statement: execute(statement, clone)
        base = ROOT / "backend/internal/modules/merchants/testdata"
        query((base / "store_suspension_fixture.sql").read_text())
        query((base / "store_suspension_verify.sql").read_text())
        query((base / "store_ownership_transfer_verify.sql").read_text())
        query((base / "store_intake_readiness_verify.sql").read_text())
        query((ROOT / "backend/internal/modules/commerce/testdata/store_schedule_verify.sql").read_text())

        def sql_query(statement):
            return query(statement)

        sql = sql_query

        def key(n):
            return f"'00000000-0000-4000-8000-000000{n}'"


        def checkout(n):
            return (f"SELECT commerce.create_order_with_tender({CUSTOMER},929002,{key(n)},"
                    "ARRAY[929002::bigint],ARRAY[1],'delivery',929002,'Address','Recipient','store',NULL,NULL,NULL,'wallet',false);")


        def change(n, rev, state):
            return f"SELECT merchants.set_store_suspension({OP},929002,{key(n)},{rev},'{state}','Synthetic review');"


        def wait_for(condition, future, message):
            until = time.monotonic() + 10
            while sql("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE " + condition + ");") != "t":
                if future.done():
                    future.result()
                    raise AssertionError(message)
                if time.monotonic() >= until:
                    raise AssertionError(message)
                time.sleep(0.02)


        def sleeping(name, future):
            wait_for(f"application_name='{name}' AND wait_event='PgSleep'", future, "Holder did not reach barrier")


        def blocked(name, future):
            wait_for(f"application_name='{name}' AND wait_event_type='Lock'", future, "Contender did not block")


        def named(name, command):
            return sql(f"SET application_name='{name}'; SET ROLE scope_runtime; " + command)


        def hold(name, command, seconds=1.5):
            return named(name, "BEGIN; " + command + f" SELECT pg_sleep({seconds}); COMMIT;")


        def run_races():
            with ThreadPoolExecutor(max_workers=4) as pool:
                # First platform schedule activation serializes with unbound checkout.
                closed_hours = "'[[],[],[],[],[],[],[]]'::jsonb"
                activation = pool.submit(hold, "schedule-first-activation",
                    f"SELECT geography.set_city_operating_hours({OP},929002,true,{closed_hours},1);")
                sleeping("schedule-first-activation", activation)
                unbound = pool.submit(named, "schedule-unbound-checkout",
                    f"DO $$ BEGIN PERFORM commerce.create_order_with_tender({CUSTOMER},929002,{key(929121)},"
                    "ARRAY[929002::bigint],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false); "
                    "RAISE EXCEPTION 'Unbound checkout passed first activation'; "
                    "EXCEPTION WHEN serialization_failure THEN NULL; END $$; SELECT 'rejected';")
                blocked("schedule-unbound-checkout", unbound)
                activation.result()
                assert unbound.result() == "rejected"
                assert sql(f"SELECT geography.set_city_operating_hours({OP},929002,false,{closed_hours},2);") == "3"
                if os.environ.get("BTHWANI_VERIFY_SCHEDULE_BOUNDARY") == "1":
                    # Hold the city lock across a Store closing boundary.
                    sql("""DO $$ DECLARE t timestamp; hours jsonb; BEGIN
                     IF extract(second FROM clock_timestamp())>50 THEN
                      PERFORM pg_sleep(61-extract(second FROM clock_timestamp())); END IF;
                     t:=date_trunc('minute',clock_timestamp() AT TIME ZONE 'Asia/Aden');
                     SELECT jsonb_agg(jsonb_build_array(jsonb_build_object('opensAt',to_char(t,'HH24:MI'),
                      'closesAt',CASE WHEN (t+interval '1 minute')::date<>t::date THEN '24:00'
                       ELSE to_char(t+interval '1 minute','HH24:MI') END)) ORDER BY n)
                     INTO hours FROM generate_series(1,7) n;
                     UPDATE merchants.store_availability SET accepting_orders=true,schedule_enabled=true,
                      weekly_hours=hours,platform_city_id=929002 WHERE store_id=929002;
                     END $$;""")
                    assert sql("SELECT merchants.store_schedule_open(929002,clock_timestamp());") == "t"
                    city_lock = pool.submit(sql, "SET application_name='schedule-city-lock'; BEGIN; "
                        "SELECT id FROM geography.cities WHERE id=929002 FOR UPDATE; "
                        "SELECT pg_sleep(greatest(0,extract(epoch FROM "
                        "date_trunc('minute',clock_timestamp())+interval '1 minute'-clock_timestamp()))+0.5); COMMIT;")
                    sleeping("schedule-city-lock", city_lock)
                    waiting = pool.submit(named, "schedule-city-checkout",
                        f"SELECT commerce.create_order_with_tender({CUSTOMER},929002,{key(929120)},"
                        "ARRAY[929002::bigint],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false);")
                    blocked("schedule-city-checkout", waiting)
                    city_lock.result()
                    assert waiting.result() == "-6", "Checkout passed a Store closure while waiting for the city lock"
                    sql("UPDATE merchants.store_availability SET schedule_enabled=false,platform_city_id=NULL "
                        "WHERE store_id=929002;")
                profile = int(sql("SELECT revision FROM merchants.store_drafts WHERE store_id=929002;"))
                owner = "'00000000-0000-4000-8000-000000929002'"

                def location(revision, point):
                    coordinates = "NULL,NULL" if point is None else point
                    return (f"SELECT merchants.set_store_discovery_location({owner},929002,{revision},"
                            f"{profile},{coordinates});")

                def review(revision, approve, reason):
                    return (f"SELECT merchants.review_store_discovery_location({OP},929002,{revision},"
                            f"{str(approve).lower()},'{reason}');")

                assert named("location-initial", location(0, "15.3,44.2")) == "1"
                assert named("location-pending", location(1, "15.4,44.3")) == "2"
                withdrawal = pool.submit(hold, "location-withdrawal", location(2, None))
                sleeping("location-withdrawal", withdrawal)
                stale = pool.submit(named, "location-stale-review", review(2, True, "Stale"))
                blocked("location-stale-review", stale)
                assert withdrawal.result() == "3" and stale.result() == "-1"
                assert named("location-reentry", location(3, "15.5,44.4")) == "4"
                approval = pool.submit(hold, "location-approval", review(4, True, "Verified"))
                sleeping("location-approval", approval)
                competing = pool.submit(named, "location-competing", review(4, False, "Rejected"))
                replay = pool.submit(named, "location-replay", review(4, True, "Verified"))
                blocked("location-competing", competing)
                blocked("location-replay", replay)
                assert approval.result() == "5" and competing.result() == "-1" and replay.result() == "5"
                assert sql("SELECT count(*) FROM merchants.store_discovery_location_reviews WHERE store_id=929002;") == "1"

                # A checkout committed before suspension retains its original order.
                first = pool.submit(hold, "suspension-checkout-holder", checkout(929111))
                sleeping("suspension-checkout-holder", first)
                suspended = pool.submit(named, "suspension-writer", change(929112, 0, "suspended"))
                blocked("suspension-writer", suspended)
                order = int(first.result())
                assert order > 0 and json.loads(suspended.result())["revision"] == "1"
                assert named("suspension-replay", checkout(929111)) == str(order)
                assert named("suspension-reject", checkout(929113)) == "-6"

                # Reactivation and a concurrent checkout serialize at the same gate.
                active = pool.submit(hold, "suspension-active-holder", change(929114, 1, "active"))
                sleeping("suspension-active-holder", active)
                during = pool.submit(named, "suspension-active-checkout", checkout(929115))
                blocked("suspension-active-checkout", during)
                assert json.loads(active.result())["revision"] == "2"
                assert int(during.result()) > 0

                # A suspension already in flight blocks and rejects a later checkout.
                suspension = pool.submit(hold, "suspension-holder", change(929116, 2, "suspended"))
                sleeping("suspension-holder", suspension)
                during = pool.submit(named, "suspension-blocked-checkout", checkout(929117))
                competing = pool.submit(named, "suspension-competing", change(929118, 2, "active"))
                replay = pool.submit(named, "suspension-command-replay", change(929116, 2, "suspended"))
                blocked("suspension-blocked-checkout", during)
                blocked("suspension-competing", competing)
                blocked("suspension-command-replay", replay)
                receipt = json.loads(suspension.result())
                assert receipt["revision"] == "3"
                assert during.result() == "-6" and competing.result() == "409"
                assert json.loads(replay.result()) == receipt
                assert sql("SELECT count(*) FROM merchants.store_suspension_decisions WHERE store_id=929002;") == "3"

                # Ownership transfer serializes checkout, competing commands and replay.
                assert json.loads(named("ownership-reactivate", change(929122, 3, "active")))["revision"] == "4"
                sql("INSERT INTO identity.people(id) VALUES(929010); "
                    "INSERT INTO identity.identity_links(provider_subject,person_id) "
                    "VALUES('00000000-0000-4000-8000-000000929010',929010); "
                    "INSERT INTO merchants.merchants(id,person_id,state) VALUES(929010,929010,'active');")
                # Prepare both competing intents and obtain consent from each owner.
                sql(f"""DO $test$ DECLARE req uuid; p jsonb; snapshot text; BEGIN
                    snapshot:=merchants.transfer_obligations_preview({OP},929002)->>'obligationsSnapshot';
                    FOREACH req IN ARRAY ARRAY[{key(929123)}::uuid,{key(929125)}::uuid] LOOP
                      p:=merchants.propose_store_transfer({OP},929002,req,0,929002,929010,
                       gen_random_uuid(),gen_random_uuid(),gen_random_uuid(),'Synthetic review',snapshot);
                      IF p->>'requestId' IS DISTINCT FROM req::text THEN RAISE EXCEPTION 'Proposal failed: %',p; END IF;
                      PERFORM merchants.consent_store_transfer('00000000-0000-4000-8000-000000929002',req);
                      p:=merchants.consent_store_transfer('00000000-0000-4000-8000-000000929010',req);
                      IF p->>'toConsentRef' IS NULL THEN RAISE EXCEPTION 'Consent failed'; END IF;
                    END LOOP;
                  END $test$;""")
                def transfer(request):
                    evidence = sql(f"SELECT jsonb_build_object('fromVerificationRef',p.from_verification_ref,"
                        "'toVerificationRef',p.to_verification_ref,'obligationsReviewRef',p.obligations_review_ref,"
                        "'fromConsentRef',f.consent_ref,'toConsentRef',t.consent_ref) "
                        "FROM merchants.store_transfer_proposals p "
                        "JOIN merchants.store_transfer_consents f ON f.request_id=p.request_id AND f.merchant_id=p.from_merchant_id "
                        "JOIN merchants.store_transfer_consents t ON t.request_id=p.request_id AND t.merchant_id=p.to_merchant_id "
                        f"WHERE p.request_id={key(request)};")
                    return (f"SELECT merchants.transfer_store_ownership({OP},929002,{key(request)},0,929002,929010,"
                            f"'{evidence}'::jsonb,'Synthetic review');")
                # Three separate contenders must all be observed waiting on this transaction.
                transfer_holder = pool.submit(hold, "ownership-holder", transfer(929123), 5)
                sleeping("ownership-holder", transfer_holder)
                transfer_checkout = pool.submit(named, "ownership-checkout", checkout(929124))
                transfer_competing = pool.submit(named, "ownership-competing", transfer(929125))
                transfer_replay = pool.submit(named, "ownership-replay", transfer(929123))
                blocked("ownership-checkout", transfer_checkout)
                blocked("ownership-competing", transfer_competing)
                blocked("ownership-replay", transfer_replay)
                transferred = json.loads(transfer_holder.result().splitlines()[0])
                new_order = int(transfer_checkout.result())
                assert transferred["revision"] == "1" and new_order > 0
                assert transfer_competing.result() == "409" and json.loads(transfer_replay.result()) == transferred
                assert sql(f"SELECT merchant_id FROM finance.order_beneficiaries WHERE order_id={new_order};") == "929010"

                # Operator deactivation wins over a later command.
                deactivation = pool.submit(sql, "SET application_name='suspension-deactivate'; BEGIN; "
                                           "UPDATE operators.operators SET state='suspended' WHERE id=929003; "
                                           "SELECT pg_sleep(1.5); COMMIT;")
                sleeping("suspension-deactivate", deactivation)
                denied = pool.submit(named, "suspension-deactivated-writer", change(929119, 3, "active"))
                blocked("suspension-deactivated-writer", denied)
                deactivation.result()
                assert denied.result() == "404"



        run_races()
    finally:
        execute(f"DROP DATABASE {clone};", database)
