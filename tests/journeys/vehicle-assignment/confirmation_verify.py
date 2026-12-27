"""Isolated cross-role confirmation and captured-vehicle browser journey."""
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
        op, merchant, captain, customer = [h.register_identity(i) for i in range(1, 5)]
        h.stage = "confirmation fixture"
        h.sql(
            "INSERT INTO identity.people(id) VALUES (1),(2),(3),(4);"
            "INSERT INTO identity.identity_links(provider_subject,person_id) VALUES "
            f"('{op.subject}',1),('{merchant.subject}',2),('{captain.subject}',3),('{customer.subject}',4);"
            "INSERT INTO operators.operators(id,person_id,state) VALUES (1,1,'active');"
            "INSERT INTO merchants.merchants(id,person_id,state) VALUES (2,2,'active');"
            "INSERT INTO fulfillment.captains(person_id,active,available_until) VALUES (3,true,clock_timestamp()+interval '2 hours');"
            "INSERT INTO fulfillment.vehicle_identity_authorities(namespace,label) VALUES ('confirmation_test','Synthetic authority');"
            "INSERT INTO fulfillment.vehicle_registry_reviewers(person_id) VALUES (1);"
            "INSERT INTO fulfillment.vehicle_policy_publishers(person_id) VALUES (1);"
            "INSERT INTO fulfillment.vehicle_assignment_operators(person_id) VALUES (1);"
        )
        h.sql(
            f"SELECT fulfillment.publish_vehicle_service_policy('{op.subject}',gen_random_uuid(),'store',0,"
            """'{"vehicleTypes":["car","motorcycle"],"documents":[],"timeZone":"UTC"}'::jsonb);"""
            f"SELECT fulfillment.publish_vehicle_service_policy('{op.subject}',gen_random_uuid(),'ride',0,"
            """'{"vehicleTypes":["car"],"documents":[],"timeZone":"UTC","rideClasses":{"economy":["car"]}}'::jsonb);"""
            f"SELECT fulfillment.publish_vehicle_service_policy('{op.subject}',gen_random_uuid(),'parcel',0,"
            """'{"vehicleTypes":["car","motorcycle"],"documents":[],"timeZone":"UTC"}'::jsonb);"""
            f"SELECT fulfillment.activate_vehicle_assignment('{op.subject}',gen_random_uuid(),1);"
        )
        vehicles = []
        for kind, plate, model, color in [("car", "CONF-101", "Sedan", "white"), ("motorcycle", "CONF-202", "Bike", "black")]:
            vehicle = json.loads(h.sql(
                f"SELECT fulfillment.register_vehicle('{captain.subject}',gen_random_uuid(),'{kind}','{plate}','{model}','{color}');"
            ))
            reviewed = json.loads(h.sql(
                f"SELECT fulfillment.review_registered_vehicle('{op.subject}',gen_random_uuid(),{vehicle['id']},{vehicle['revision']},"
                f"'verified','ok','confirmation_test','REF{len(vehicles)+1}',NULL);"
            ))
            vehicles.append(reviewed["id"])
        selection = json.loads(h.sql(
            f"SELECT fulfillment.select_registered_vehicle('{captain.subject}',gen_random_uuid(),{vehicles[0]},0);"
        ))
        h.check("Captain has the initial verified selection", selection["vehicleId"] == vehicles[0])
        store = int(h.sql(f"SELECT merchants.create_draft('{merchant.subject}',gen_random_uuid(),'Confirmation Store');"))
        city = int(h.sql(f"SELECT geography.create_city('{op.subject}','YE','Aden');"))
        area = int(h.sql(f"SELECT geography.create_service_area('{op.subject}',{city},'Crater');"))
        h.sql(
            f"SELECT merchants.save_categorized_draft('{merchant.subject}',{store},1,'Confirmation Store','Aden','Main Street',(SELECT id FROM merchants.discovery_categories WHERE destination='stores' AND name_ar='البقالات والسوبر ماركت'),'submitted');"
            f"SELECT merchants.review_submission('{op.subject}',{store},2,'publish','');"
            f"INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,"
            f"handover_method,delivery_source,delivery_service_area_id,delivery_city_name,delivery_service_area_name,delivery_address,recipient_name) "
            f"VALUES (9971001,gen_random_uuid(),4,{store},'ready','YER',1000,'delivery','bthwani',{area},'Aden','Crater','Main Street','Customer');"
            "INSERT INTO finance.journal_entries(id,idempotency_key,reference_type,reference_id,currency,amount_minor) "
            "VALUES (9971001,'order_hold:9971001','order_hold',9971001,'YER',1000);"
        )
        item = int(h.sql(
            f"SELECT catalog.create_item('{merchant.subject}',{store},gen_random_uuid(),"
            "'Synthetic item','piece',1000,'YER',2,true);"
        ))
        h.sql(
            "INSERT INTO commerce.order_items(order_id,item_id,catalog_stock_id,stock_id,title,unit,"
            "unit_price_minor,quantity,line_total_minor) "
            f"SELECT 9971001,id,stock_id,stock_id,'Synthetic item','piece',1000,1,1000 "
            f"FROM catalog.store_items WHERE id={item};"
        )
        h.stage = "confirmation browser"
        result = subprocess.run(
            [os.environ.get("BTHWANI_NODE", "node"), str(ROOT / "tests/journeys/vehicle-assignment/confirmation-browser.cjs")],
            input=json.dumps([h.url, [[i.email, i.password] for i in (merchant, captain, customer)], store, 9971001]),
            text=True, capture_output=True, timeout=180, check=False,
            env={**os.environ, "BTHWANI_WORKTREE": str(ROOT)},
        )
        if result.returncode:
            raise RuntimeError(redact_diagnostic(result.stderr[-3500:]))
        h.check("Merchant, Captain and Customer browser journey passed", True)
        captured = json.loads(h.sql(
            "SELECT assigned_vehicle FROM commerce.customer_orders WHERE id=9971001 AND provider_subject="
            f"'{customer.subject}';"
        ))
        h.check("Durable readback uses the reconfirmed vehicle", captured["plateNumber"] == "CONF-202")
        print(f"RESULT {h.checks} cross-role checks in {time.monotonic()-started:.2f}s", flush=True)


if __name__ == "__main__":
    main()
