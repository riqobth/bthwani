"""Verify the final offer slot and competing selections in an isolated database."""
from concurrent.futures import ThreadPoolExecutor
from threading import Barrier
from uuid import uuid4
import json


def verify(execute, database):
    clone = "ride_offer_limits_" + uuid4().hex
    execute(f"CREATE DATABASE {clone} TEMPLATE {database};", database)

    def sql(statement):
        return execute(statement, clone)

    customer = str(uuid4())
    captains = [str(uuid4()) for _ in range(6)]
    try:
        sql("""
          INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE SELECT x FROM generate_series(939101,939107) AS x;
          INSERT INTO fulfillment.captains(person_id,active,availability_revision,available_until)
           SELECT x,true,1,clock_timestamp()+interval '10 minutes' FROM generate_series(939102,939107) AS x;
          UPDATE fulfillment.captains SET service='passenger' WHERE person_id BETWEEN 939102 AND 939107;
          INSERT INTO geography.cities(id,country_code,name,active,revision,created_by) OVERRIDING SYSTEM VALUE
           VALUES(939110,'YE','Concurrent offers',true,1,939101);
          INSERT INTO geography.service_areas(id,city_id,name,active,revision,created_by) OVERRIDING SYSTEM VALUE
           VALUES(939111,939110,'Area',true,1,939101);
          UPDATE fulfillment.vehicle_assignment_activation SET active=false WHERE id=1;
        """ + f"INSERT INTO identity.identity_links(provider_subject,person_id) VALUES ('{customer}',939101)," +
            ",".join(f"('{subject}',{939102+i})" for i, subject in enumerate(captains)) + ";")
        ride = json.loads(sql(f"SELECT mobility.request_ride('{customer}',939111,'A',939111,'B','economy',"
                              f"'{uuid4()}',NULL,NULL,NULL,NULL,NULL,NULL);"))
        rid, revision = ride["id"], ride["revision"]

        def submit(subject):
            return json.loads(sql(f"SET ROLE scope_runtime; SELECT mobility.submit_ride_offer('{subject}',"
                                  f"{rid},{revision},90000,NULL,NULL,NULL);"))

        for subject in captains[:4]:
            assert isinstance(submit(subject), dict)
        barrier = Barrier(2)

        def compete(subject):
            barrier.wait(timeout=15)
            return submit(subject)

        with ThreadPoolExecutor(max_workers=2) as pool:
            results = list(pool.map(compete, captains[4:]))
        winners = [r for r in results if isinstance(r, dict)]
        assert len(winners) == 1 and 409 in results, results
        assert sql(f"SELECT count(*) FROM mobility.ride_fare_offers WHERE ride_id={rid};") == "5"
        offers = json.loads(sql(f"SELECT json_agg(id ORDER BY id) FROM mobility.ride_fare_offers WHERE ride_id={rid};"))
        barrier = Barrier(2)

        def select(offer):
            barrier.wait(timeout=15)
            return json.loads(sql(f"SET ROLE scope_runtime; SELECT mobility.select_ride_offer('{customer}',"
                                  f"{rid},{revision},{offer});"))

        with ThreadPoolExecutor(max_workers=2) as pool:
            selections = list(pool.map(select, offers[:2]))
        assert sum(isinstance(r, dict) and r["status"] == "assigned" for r in selections) == 1, selections
        assert 409 in selections, selections
        assert sql(f"SELECT count(*) FROM mobility.ride_fare_offers WHERE ride_id={rid} AND selected_at IS NOT NULL;") == "1"
        print("PASS bounded offer submission and selection concurrency")
    finally:
        execute(f"DROP DATABASE {clone} WITH (FORCE);", database)
