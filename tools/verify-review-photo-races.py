"""Check review publication and photo changes against a disposable database."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from threading import Barrier
import json


def verify(sql, database):
    clone = "review_photo_race"
    sql(f"CREATE DATABASE {clone} TEMPLATE {database};")
    try:
        def query(statement):
            return sql(statement, clone)

        fixture = (Path(__file__).resolve().parents[1] /
                   "backend/internal/modules/discovery/testdata/store_review_photos_verify.sql").read_text()
        query(fixture.split("DO $$", 1)[0] + "COMMIT;")
        customer = "'00000000-0000-4000-8000-000000944001'"
        operator = "'00000000-0000-4000-8000-000000944003'"
        image = "decode('ffd8ff000102030405060708090a0b0c','hex')"

        def race(statements):
            barrier = Barrier(len(statements))

            def execute(statement):
                barrier.wait(timeout=20)
                return query("SELECT " + statement + ";")

            with ThreadPoolExecutor(max_workers=len(statements)) as pool:
                return list(pool.map(execute, statements))

        results = race([
            f"discovery.review_photo({customer},944005,'customer','upload',gen_random_uuid(),0,1,{image},NULL)",
            f"discovery.decide_review({operator},944006,1,'published','Approved')",
        ])
        assert results[1] != "409", results
        current = json.loads(query(f"SELECT discovery.review_photo({operator},944006,'operator','read',NULL,NULL,NULL,NULL,NULL);"))
        if results[0] == "409":
            query(f"SELECT discovery.review_photo({customer},944005,'customer','upload',gen_random_uuid(),0,2,{image},NULL);")
            current = json.loads(query(f"SELECT discovery.review_photo({operator},944006,'operator','read',NULL,NULL,NULL,NULL,NULL);"))
        assert current["canApprove"] and current["revision"] == "1", current
        results = race([
            f"discovery.review_photo({operator},944006,'operator','approve',gen_random_uuid(),1,2,NULL,'Approved')",
            f"discovery.review_photo({customer},944005,'customer','discard',gen_random_uuid(),1,2,NULL,NULL)",
        ])
        assert results.count("409") == 1, results
        final = json.loads(query(f"SELECT discovery.review_photo({operator},944006,'operator','read',NULL,NULL,NULL,NULL,NULL);"))
        assert final["revision"] == "2" and not final["candidate"], final
        print("PASS concurrent review publication, photo approval and discard")
    finally:
        sql(f"DROP DATABASE {clone};")
