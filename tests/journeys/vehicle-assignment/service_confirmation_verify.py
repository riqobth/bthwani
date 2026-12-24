"""Qualify ride and parcel vehicle confirmation through the affected Web applications."""
import json
import os
import pathlib
import subprocess
import sys
import time
import uuid

ROOT = pathlib.Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tests/journeys/_shared"))
from harness import RuntimeHarness, redact_diagnostic  # noqa: E402


def main():
    if os.environ.get("BTHWANI_BROWSER") != "1":
        raise SystemExit("This journey requires BTHWANI_BROWSER=1.")
    started = time.monotonic()
    with RuntimeHarness(ROOT, tmpfs=True) as h:
        operator, customer, rider, courier = [h.register_identity(i) for i in range(1, 5)]
        h.stage = "service confirmation fixture"
        h.sql(
            "INSERT INTO identity.people(id) VALUES (1),(2),(3),(4);"
            "INSERT INTO identity.identity_links(provider_subject,person_id) VALUES "
            f"('{operator.subject}',1),('{customer.subject}',2),('{rider.subject}',3),('{courier.subject}',4);"
            "INSERT INTO operators.operators(id,person_id,state) VALUES (1,1,'active');"
            "INSERT INTO fulfillment.captains(person_id,active,available_until) VALUES "
            "(3,true,clock_timestamp()+interval '2 hours'),(4,true,clock_timestamp()+interval '2 hours');"
            "INSERT INTO fulfillment.vehicle_identity_authorities(namespace,label) VALUES ('confirmation_test','Synthetic authority');"
            "INSERT INTO fulfillment.vehicle_registry_reviewers(person_id) VALUES (1);"
            "INSERT INTO fulfillment.vehicle_policy_publishers(person_id) VALUES (1);"
            "INSERT INTO fulfillment.vehicle_assignment_operators(person_id) VALUES (1);"
        )
        for service, policy in [
            ("store", '{"vehicleTypes":["car"],"documents":[],"timeZone":"UTC"}'),
            ("ride", '{"vehicleTypes":["car"],"documents":[],"timeZone":"UTC","rideClasses":{"economy":["car"]}}'),
            ("parcel", '{"vehicleTypes":["car"],"documents":[],"timeZone":"UTC"}'),
        ]:
            h.sql(f"SELECT fulfillment.publish_vehicle_service_policy('{operator.subject}',gen_random_uuid(),'{service}',0,'{policy}'::jsonb);")
        h.sql(f"SELECT fulfillment.activate_vehicle_assignment('{operator.subject}',gen_random_uuid(),1);")
        vehicle_ids = []
        for actor, plate in [(rider, "RIDE-101"), (courier, "PARC-101")]:
            vehicle = json.loads(h.sql(
                f"SELECT fulfillment.register_vehicle('{actor.subject}',gen_random_uuid(),'car','{plate}','Sedan','white');"
            ))
            reviewed = json.loads(h.sql(
                f"SELECT fulfillment.review_registered_vehicle('{operator.subject}',gen_random_uuid(),{vehicle['id']},"
                f"{vehicle['revision']},'verified','ok','confirmation_test','{plate.replace('-', '')}',NULL);"
            ))
            selected = json.loads(h.sql(
                f"SELECT fulfillment.select_registered_vehicle('{actor.subject}',gen_random_uuid(),{reviewed['id']},0);"
            ))
            h.check("Verified vehicle selected for " + plate, selected["vehicleId"] == reviewed["id"])
            vehicle_ids.append(reviewed["id"])

        city = int(h.sql(f"SELECT geography.create_city('{operator.subject}','YE','Aden');"))
        area = int(h.sql(f"SELECT geography.create_service_area('{operator.subject}',{city},'Crater');"))
        address = {"pickupAreaId": area, "pickupAddress": "Pickup", "dropoffAreaId": area, "dropoffAddress": "Dropoff"}

        def call(path, actor, method="GET", body=None):
            return h.call(path, method, body, headers=actor.headers)

        status, ride = call("/mobility/rides", customer, "POST", {**address, "vehicleClass": "economy", "requestId": str(uuid.uuid4())})
        h.check("Ride request created", status == 201)
        status, ride = call(f"/operator/mobility/rides/{ride['id']}/quote", operator, "POST",
                            {"revision": 1, "fareMinor": 1500, "fareCurrency": "YER"})
        h.check("Ride quote recorded", status == 200)
        status, ride = call(f"/mobility/rides/{ride['id']}/approve-fare", customer, "POST", {"revision": 2})
        h.check("Ride fare approved", status == 200 and ride["fareApproved"])

        parcel_input = {
            **address, "requestId": str(uuid.uuid4()), "recipientName": "Recipient",
            "parcelDescription": "Synthetic parcel", "pickupLatitude": 15.35, "pickupLongitude": 44.20,
            "dropoffLatitude": 15.36, "dropoffLongitude": 44.21,
        }
        status, parcel = call("/logistics/parcels", customer, "POST", parcel_input)
        h.check("Parcel request created", status == 201)
        status, parcel = call(f"/operator/logistics/parcels/{parcel['id']}/status", operator, "POST", {
            "revision": 1, "status": "quoted", "quoteMinor": 1500, "quoteCurrency": "YER", "operatorNote": "Synthetic quote",
        })
        h.check("Parcel quote recorded", status == 200)
        status, parcel = call(f"/logistics/parcels/{parcel['id']}/approve-quote", customer, "POST", {"revision": 2})
        h.check("Parcel quote approved", status == 200 and parcel["quoteApproved"])

        h.stage = "service confirmation browser"
        result = subprocess.run(
            [os.environ.get("BTHWANI_NODE", "node"), str(ROOT / "tests/journeys/vehicle-assignment/service-confirmation-browser.cjs")],
            input=json.dumps([h.url, [[a.email, a.password] for a in (rider, courier, customer)],
                              [ride["id"], parcel["id"]], vehicle_ids]),
            text=True, capture_output=True, timeout=180, check=False,
            env={**os.environ, "BTHWANI_WORKTREE": str(ROOT)},
        )
        if result.returncode:
            raise RuntimeError(redact_diagnostic(result.stderr[-3500:]))
        h.check("Ride and Parcel browser confirmations passed", True)
        for endpoint, actor, plate in [
            ("/mobility/rides", rider, "RIDE-101"), ("/logistics/parcels", courier, "PARC-101"),
        ]:
            status, rows = call(endpoint, customer)
            h.check("Customer retains confirmed vehicle for " + endpoint,
                    status == 200 and len(rows) == 1 and rows[0]["assignedVehicle"]["plateNumber"] == plate)
            cap_path = "/captain/rides" if "rides" in endpoint else "/captain/parcels"
            status, rows = call(cap_path, actor)
            h.check("Captain retains confirmed vehicle for " + endpoint,
                    status == 200 and len(rows) == 1 and rows[0]["assignedVehicle"]["plateNumber"] == plate)
        print(f"RESULT {h.checks} service confirmation checks in {time.monotonic()-started:.2f}s", flush=True)


if __name__ == "__main__":
    main()
