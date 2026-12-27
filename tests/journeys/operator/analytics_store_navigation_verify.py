"""Verify ranked Store navigation against an isolated Operator runtime."""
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
        h.stage = "ranked Store navigation fixture"
        h.sql(
            "INSERT INTO identity.people(id) VALUES (1),(2),(3);"
            "INSERT INTO identity.identity_links(provider_subject,person_id) VALUES "
            f"('{operator.subject}',1),('{merchant.subject}',2),('{customer.subject}',3);"
            "INSERT INTO operators.operators(id,person_id,state) VALUES (1,1,'active');"
            "INSERT INTO merchants.merchants(id,person_id,state) VALUES (2,2,'active');"
        )
        stores = []
        for name in ("Ranked Store A", "Ranked Store B"):
            store = int(h.sql(f"SELECT merchants.create_draft('{merchant.subject}',gen_random_uuid(),'{name}');"))
            h.sql(
                f"SELECT merchants.save_categorized_draft('{merchant.subject}',{store},1,'{name}','Aden','Main Street',(SELECT id FROM merchants.discovery_categories WHERE destination='stores' AND name_ar='البقالات والسوبر ماركت'),'submitted');"
                f"SELECT merchants.review_submission('{operator.subject}',{store},2,'publish','');"
            )
            stores.append({"id": store, "name": name, "orders": []})
        h.sql(
            "INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,created_at) VALUES "
            f"(9973001,gen_random_uuid(),3,{stores[0]['id']},'completed','YER',300,now()-interval '1 day'),"
            f"(9973002,gen_random_uuid(),3,{stores[0]['id']},'completed','YER',200,now()-interval '40 days'),"
            f"(9973003,gen_random_uuid(),3,{stores[0]['id']},'pending','YER',100,now()),"
            f"(9973004,gen_random_uuid(),3,{stores[1]['id']},'completed','YER',500,now()-interval '2 days');"
        )
        stores[0]["orders"] = [9973001, 9973002]
        stores[1]["orders"] = [9973004]
        status, summary = h.call("/operator/analytics/summary?days=7", headers=operator.headers)
        h.check("Ranked published Stores appear in the authorized summary",
                status == 200 and {s["storeId"] for s in summary["topStores"]} == {s["id"] for s in stores})
        for store in stores:
            status, page = h.call(f"/operator/orders/monitor?storeId={store['id']}&status=completed", headers=operator.headers)
            h.check("Scoped completed order readback",
                    status == 200 and {row["id"] for row in page["items"]} == set(store["orders"]))
        h.stage = "ranked Store navigation browser"
        result = subprocess.run(
            [os.environ.get("BTHWANI_NODE", "node"), str(ROOT / "tests/journeys/operator/analytics-store-navigation-browser.cjs")],
            input=json.dumps([h.url, [operator.email, operator.password], stores]),
            text=True, capture_output=True, timeout=90, env={**os.environ, "BTHWANI_WORKTREE": str(ROOT)},
        )
        if result.returncode:
            raise RuntimeError(redact_diagnostic(result.stderr[-3500:]))
        print(result.stdout.strip(), flush=True)
        h.check("Authenticated Operator follows both ranked Store actions", True)
        print(f"RESULT {h.checks} checks in {time.monotonic()-started:.2f}s", flush=True)


if __name__ == "__main__":
    main()
