"""Exercise Store support grant replay and revocation against a disposable database."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from threading import Barrier
import json
import time


def verify(sql, database):
    fixture = (Path(__file__).resolve().parents[1] /
               "backend/internal/modules/identity/testdata/store_support_access_verify.sql").read_text()
    setup = fixture.split("DO $test$", 1)[0] + "COMMIT;"
    sql(setup, database)
    owner = "00000000-0000-4000-8000-000000917001"
    operator = "00000000-0000-4000-8000-000000917003"
    request = "00000000-0000-4000-8000-000000917201"
    grant = (f"SELECT identity.grant_store_support_access('{owner}',917001,917001,917003,"
             f"'{request}',300,'Concurrent review');")
    barrier = Barrier(2, timeout=15)

    def issue():
        barrier.wait()
        return json.loads(sql(grant, database))

    with ThreadPoolExecutor(max_workers=2) as pool:
        results = list(pool.map(lambda _: issue(), range(2)))
    if results[0] != results[1]:
        raise RuntimeError("Concurrent Store support retries returned different grants")
    grant_id = results[0]["id"]
    if sql(f"SELECT count(*) FROM identity.support_temporary_grant_events WHERE grant_id={grant_id};", database) != "1":
        raise RuntimeError("Concurrent Store support retries created duplicate events")

    with ThreadPoolExecutor(max_workers=2) as pool:
        revoke = pool.submit(sql, f"""BEGIN;
          SELECT identity.revoke_store_support_access('{owner}',917001,{grant_id},1,gen_random_uuid(),'Finished');
          SELECT pg_advisory_xact_lock(981055); SELECT pg_sleep(1); COMMIT;""", database)
        deadline = time.monotonic() + 10
        while sql("SELECT pg_try_advisory_xact_lock(981055);", database) != "f":
            if revoke.done() or time.monotonic() > deadline:
                raise RuntimeError("Could not coordinate Store support revocation")
            time.sleep(0.02)
        read = pool.submit(sql, f"SELECT identity.read_store_support_access('{operator}',917001);", database)
        revoke.result()
        if read.result() != "403":
            raise RuntimeError("A concurrently revoked Store support grant authorized a read")
    if sql("SELECT count(*) FROM identity.support_store_access_reads;", database) != "0":
        raise RuntimeError("A denied Store support read was recorded as authorized")
