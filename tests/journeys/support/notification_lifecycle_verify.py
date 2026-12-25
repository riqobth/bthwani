"""Verify private notification reauthorization against isolated services."""
import json
import os
import pathlib
import subprocess
import sys
import time

ROOT = pathlib.Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tests/journeys/_shared"))
from harness import RuntimeHarness, redact_diagnostic  # noqa: E402


def main():
    if os.environ.get("BTHWANI_BROWSER") != "1":
        raise SystemExit("This journey requires BTHWANI_BROWSER=1.")
    started = time.monotonic()
    with RuntimeHarness(ROOT, tmpfs=True) as h:
        operator, merchant, customer = [h.register_identity(i) for i in (1, 2, 3)]
        h.stage = "notification lifecycle fixture"
        h.sql(
            "INSERT INTO identity.people(id) VALUES (1),(2),(3);"
            "INSERT INTO identity.identity_links(provider_subject,person_id) VALUES "
            f"('{operator.subject}',1),('{merchant.subject}',2),('{customer.subject}',3);"
            "INSERT INTO operators.operators(id,person_id,state) VALUES (1,1,'active');"
            "INSERT INTO merchants.merchants(id,person_id,state) VALUES (2,2,'active');"
        )
        store = int(h.sql(f"SELECT merchants.create_draft('{merchant.subject}',gen_random_uuid(),'Notification store');"))
        h.sql(
            f"SELECT merchants.save_draft('{merchant.subject}',{store},1,'Notification store','Aden','Main Street','Grocery','submitted');"
            f"SELECT merchants.review_submission('{operator.subject}',{store},2,'publish','');"
        )
        city = int(h.sql(f"SELECT geography.create_city('{operator.subject}','YE','Aden');"))
        area = int(h.sql(f"SELECT geography.create_service_area('{operator.subject}',{city},'Crater');"))
        order = 9972001
        h.sql(
            "INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,"
            "handover_method,delivery_source,delivery_service_area_id,delivery_city_name,delivery_service_area_name,delivery_address,recipient_name) "
            f"VALUES ({order},gen_random_uuid(),3,{store},'accepted','YER',1000,'delivery','bthwani',{area},'Aden','Crater','Main Street','Customer');"
        )
        case = json.loads(h.sql(f"SELECT support.create_case('{customer.subject}',{order},gen_random_uuid(),'Synthetic support','Initial question');"))
        other = json.loads(h.sql(f"SELECT support.create_case('{customer.subject}',{order},gen_random_uuid(),'Other synthetic support','Other question');"))
        h.sql(
            f"SELECT support.reply('{operator.subject}',true,{case['id']},gen_random_uuid(),'Synthetic reply');"
            f"SELECT commerce.send_order_message('{merchant.subject}',{order},{store},gen_random_uuid(),'Merchant message');"
            f"SELECT commerce.send_order_message('{customer.subject}',{order},NULL,gen_random_uuid(),'Customer message');"
        )
        for path, actor in [
            ("/me/support/notifications", customer), ("/me/support/notification-history", customer),
            ("/me/order-message-history", customer), (f"/stores/{store}/order-message-history", merchant),
        ]:
            status, page = h.call(path, headers=actor.headers)
            h.check("Authorized notification read " + path.split("/")[-1], status == 200 and bool(page["items"]))
        h.stage = "notification lifecycle browser"
        result = subprocess.run(
            [os.environ.get("BTHWANI_NODE", "node"), str(ROOT / "tests/journeys/support/notification-lifecycle-browser.cjs")],
            input=json.dumps([h.url, [customer.email, customer.password], [merchant.email, merchant.password], store, order, case["id"], other["id"]]),
            text=True, capture_output=True, timeout=150, env={**os.environ, "BTHWANI_WORKTREE": str(ROOT)},
        )
        if result.returncode:
            raise RuntimeError(redact_diagnostic(result.stderr[-3500:]))
        print(result.stdout.strip(), flush=True)
        h.check("Customer and Merchant notification lifecycle passed in Chrome", True)
        h.sql(f"UPDATE identity.store_access_grants SET revoked_at=clock_timestamp() WHERE store_id={store} AND person_id=2;")
        for path in (f"/stores/{store}/order-message-history", f"/stores/{store}/order-message-notifications"):
            status, _ = h.call(path, headers=merchant.headers)
            h.check("Revoked Store grant denies " + path.split("/")[-1], status in (401, 403, 404))
        status, page = h.call("/me/order-message-history", headers=customer.headers)
        h.check("Store revocation leaves Customer history available", status == 200 and bool(page["items"]))
        print(f"RESULT {h.checks} checks in {time.monotonic()-started:.2f}s", flush=True)


if __name__ == "__main__":
    main()
