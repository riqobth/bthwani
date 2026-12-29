"""Verify synthetic delivery funding activation and owner-grant serialization."""
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import time

ROOT = Path(__file__).resolve().parents[1]


def verify(sql, database):
    clone = "delivery_funding_race"
    sql(f"CREATE DATABASE {clone} TEMPLATE {database};", database)
    try:
        def query(statement):
            return sql(statement, clone)

        fixture = (ROOT / "backend/internal/modules/finance/testdata/delivery_funding_agreement_verify.sql").read_text()
        query(fixture.split("DO $test$", 1)[0] + "COMMIT;")
        operator = "'00000000-0000-4000-8000-000000926421'"
        owner = "'00000000-0000-4000-8000-000000926422'"

        def key(number):
            return f"'00000000-0000-4000-8000-000000{number}'"

        first, competing, replacement, revoked = [key(n) for n in range(926451, 926455)]
        request, next_request, final_request = [key(n) for n in range(926461, 926464)]

        def propose(version, previous):
            result = json.loads(query(f"SET ROLE scope_runtime; SELECT finance.propose_delivery_funding("
                                      f"{operator},926422,'USD',{version},{previous},'platform');"))
            if "versionId" not in result:
                raise RuntimeError(f"Funding proposal failed: {result}")
            receipt = json.loads(query(f"SET ROLE scope_runtime; SELECT finance.consent_delivery_funding("
                                       f"{owner},926422,{version});"))
            if "evidenceRef" not in receipt:
                raise RuntimeError(f"Funding consent failed: {receipt}")

        def activation(version, request_id):
            return f"SELECT finance.activate_delivery_funding({operator},{version},{request_id});"

        def wait_for(statement, future, message):
            deadline = time.monotonic() + 10
            while query(statement) != "t":
                if future.done():
                    future.result()
                    raise RuntimeError(message)
                if time.monotonic() >= deadline:
                    raise RuntimeError(message)
                time.sleep(0.02)

        def sleeping(name):
            return ("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='" + name +
                    "' AND wait_event='PgSleep');")

        def blocked(name):
            return ("SELECT EXISTS(SELECT FROM pg_stat_activity WHERE application_name='" + name +
                    "' AND wait_event_type='Lock');")

        propose(first, "NULL")
        propose(competing, "NULL")
        with ThreadPoolExecutor(max_workers=3) as pool:
            holder = pool.submit(query, "SET application_name='funding-holder'; SET ROLE scope_runtime; BEGIN; "
                                 + activation(first, request) + " SELECT pg_sleep(1.5); COMMIT;")
            wait_for(sleeping("funding-holder"), holder, "Activation did not hold its locks")
            replay = pool.submit(query, "SET application_name='funding-replay'; SET ROLE scope_runtime; "
                                 + activation(first, request))
            contender = pool.submit(query, "SET application_name='funding-contender'; SET ROLE scope_runtime; "
                                    + activation(competing, next_request))
            wait_for(blocked("funding-replay"), replay, "Replay did not wait for the original request")
            wait_for(blocked("funding-contender"), contender, "Competing activation did not wait")
            holder_result = json.loads(holder.result())
            if json.loads(replay.result()) != holder_result or contender.result() != "409":
                raise RuntimeError("Activation replay or compare-and-swap failed")

            propose(replacement, first)
            holder = pool.submit(query, "SET application_name='funding-activate'; SET ROLE scope_runtime; BEGIN; "
                                 + activation(replacement, next_request) + " SELECT pg_sleep(1.5); COMMIT;")
            wait_for(sleeping("funding-activate"), holder, "Replacement did not hold its grant")
            revoke = pool.submit(query, "SET application_name='funding-revoke'; "
                                 "UPDATE identity.store_access_grants SET revoked_at=clock_timestamp() "
                                 "WHERE person_id=926422 AND store_id=926422;")
            wait_for(blocked("funding-revoke"), revoke, "Grant revocation did not wait for activation")
            if "evidenceRef" not in json.loads(holder.result()):
                raise RuntimeError("Replacement activation failed")
            revoke.result()

            query("UPDATE identity.store_access_grants SET revoked_at=NULL WHERE person_id=926422 AND store_id=926422;")
            propose(revoked, replacement)
            revoke = pool.submit(query, "SET application_name='funding-revoke-first'; BEGIN; "
                                 "UPDATE identity.store_access_grants SET revoked_at=clock_timestamp() "
                                 "WHERE person_id=926422 AND store_id=926422; SELECT pg_sleep(1.5); COMMIT;")
            wait_for(sleeping("funding-revoke-first"), revoke, "Revocation did not hold its grant")
            activation_after_revoke = pool.submit(query, "SET application_name='funding-after-revoke'; "
                                                   "SET ROLE scope_runtime; " + activation(revoked, final_request))
            wait_for(blocked("funding-after-revoke"), activation_after_revoke,
                     "Activation did not wait for an in-flight revocation")
            revoke.result()
            if activation_after_revoke.result() != "409":
                raise RuntimeError("Revoked owner consent authorized activation")
        if query(f"SELECT finance.checkout_delivery_funding(926422,'USD')->>'versionId'={replacement};") != "t":
            raise RuntimeError("Concurrent activation changed the committed funding version")
        if query(f"SELECT count(*) FROM finance.delivery_funding_activations WHERE version_id={revoked};") != "0":
            raise RuntimeError("Revoked activation was persisted")
    finally:
        sql(f"DROP DATABASE {clone};", database)
