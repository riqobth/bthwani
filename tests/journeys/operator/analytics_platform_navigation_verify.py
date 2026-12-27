"""Verify platform analytics actions against their authorized operational views."""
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
        h.stage = "platform navigation fixture"
        h.sql(
            "INSERT INTO identity.people(id) VALUES (1),(2),(3),(4),(5);"
            "INSERT INTO identity.identity_links(provider_subject,person_id) VALUES "
            f"('{operator.subject}',1),('{merchant.subject}',2),('{customer.subject}',3);"
            "INSERT INTO operators.operators(id,person_id,state) VALUES (1,1,'active');"
            "INSERT INTO merchants.merchants(id,person_id,state) VALUES (2,2,'active');"
            "INSERT INTO fulfillment.captains(person_id,active) VALUES (4,true),(5,false);"
        )
        stores = []
        for name, stage in (("Direct published", "published"), ("Pending review", "submitted")):
            store = int(h.sql(f"SELECT merchants.create_draft('{merchant.subject}',gen_random_uuid(),'{name}');"))
            h.sql(f"SELECT merchants.save_categorized_draft('{merchant.subject}',{store},1,'{name}','Aden','Main Street',(SELECT id FROM merchants.discovery_categories WHERE destination='stores' AND name_ar='البقالات والسوبر ماركت'),'submitted');")
            if stage == "published":
                h.sql(f"SELECT merchants.review_submission('{operator.subject}',{store},2,'publish','');")
            stores.append(store)
        h.sql(
            "INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor) VALUES "
            f"(9974001,gen_random_uuid(),3,{stores[0]},'completed','YER',300);"
            "INSERT INTO finance.journal_entries(id,idempotency_key,reference_type,reference_id,currency,amount_minor) VALUES "
            "(9974001,'order_hold:9974001','order_hold',9974001,'YER',300);"
            f"SELECT support.create_case('{customer.subject}',9974001,gen_random_uuid(),'Open support','First message');"
            f"SELECT support.create_case('{customer.subject}',9974001,gen_random_uuid(),'Resolved support','First message');"
            f"SELECT support.resolve('{operator.subject}',(SELECT id FROM support.cases WHERE subject='Resolved support'),'Resolved');"
        )
        status, summary = h.call("/operator/analytics/summary?days=7", headers=operator.headers)
        h.check("Snapshot counts match fixture", status == 200 and summary["platform"] == {
            "publishedStores": 1, "pendingStores": 1, "activeCaptains": 1,
            "openSupportCases": 1, "unsettledOrders": 1,
        })
        status, rows = h.call("/operator/published-stores", headers=operator.headers)
        h.check("Directory contains only direct published Store",
                status == 200 and [r["id"] for r in rows] == [stores[0]] and rows[0]["stage"] == "published")
        status, _ = h.call("/operator/published-stores", headers=customer.headers)
        h.check("Customer cannot read Operator directory", status == 403)
        status, _ = h.call("/operator/published-stores")
        h.check("Anonymous cannot read Operator directory", status == 401)
        h.sql("UPDATE operators.operators SET state='suspended' WHERE id=1;")
        status, _ = h.call("/operator/published-stores", headers=operator.headers)
        h.check("Suspended Operator loses directory access", status == 403)
        h.sql("UPDATE operators.operators SET state='active' WHERE id=1;")
        status, rows = h.call("/public/stores")
        h.check("Direct-only Store is absent from marketplace", status == 200 and stores[0] not in {r["id"] for r in rows})
        postman = os.environ.get("BTHWANI_POSTMAN")
        if postman:
            sys.path.insert(0, str(ROOT / "tests/journeys/merchant-store-access/qualification"))
            from postman_evidence import run_collection
            h.stage = "platform directory Postman"
            run_collection(
                pathlib.Path(postman).resolve(), ROOT / "tests/journeys/contract/analytics-platform",
                ROOT / "backend/contracts/http/openapi.json",
                {"baseUrl": h.url, "tokenOperator": operator.token, "tokenCustomer": customer.token, "storeId": stores[0]},
                h.check,
            )
        h.stage = "platform analytics browser navigation"
        result = subprocess.run(
            [os.environ.get("BTHWANI_NODE", "node"), str(ROOT / "tests/journeys/operator/analytics-platform-navigation-browser.cjs")],
            input=json.dumps([h.url, [operator.email, operator.password], stores]),
            text=True, capture_output=True, timeout=120, env={**os.environ, "BTHWANI_WORKTREE": str(ROOT)},
        )
        if result.returncode:
            raise RuntimeError(redact_diagnostic(result.stderr[-3500:]))
        print(result.stdout.strip(), flush=True)
        h.check("Operator follows all five contextual actions", True)
        print(f"RESULT {h.checks} checks in {time.monotonic()-started:.2f}s", flush=True)


if __name__ == "__main__":
    main()
