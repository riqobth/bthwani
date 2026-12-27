"""Verify policy readback after changes in the owning workspaces."""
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
sys.path.insert(0, str(ROOT / "tests/journeys/merchant-store-access/qualification"))
from postman_evidence import run_collection  # noqa: E402


def verify(h, operator, merchant, ordinary, *, people, browser, postman):
    op_id, merchant_id, ordinary_id = people
    h.stage = "policy readback fixture"
    h.sql(
        f"INSERT INTO identity.people(id) VALUES ({op_id}),({merchant_id}),({ordinary_id});"
        "INSERT INTO identity.identity_links(provider_subject,person_id) VALUES "
        f"('{operator.subject}',{op_id}),('{merchant.subject}',{merchant_id}),('{ordinary.subject}',{ordinary_id});"
        f"INSERT INTO operators.operators(id,person_id,state) VALUES ({op_id},{op_id},'active'),({ordinary_id},{ordinary_id},'active');"
        f"INSERT INTO merchants.merchants(id,person_id,state) VALUES ({merchant_id},{merchant_id},'active');"
    )
    store = int(h.sql(f"SELECT merchants.create_draft('{merchant.subject}',gen_random_uuid(),'Policy Store');"))
    h.sql(
        f"SELECT merchants.save_categorized_draft('{merchant.subject}',{store},1,'Policy Store','Aden','Main Street',(SELECT id FROM merchants.discovery_categories WHERE destination='stores' AND name_ar='البقالات والسوبر ماركت'),'submitted');"
        f"SELECT merchants.review_submission('{operator.subject}',{store},2,'publish','');"
    )
    h.sql(f"INSERT INTO finance.store_commission_publishers(person_id,store_id) VALUES ({op_id},{store});")
    second = int(h.sql(f"SELECT merchants.create_draft('{merchant.subject}',gen_random_uuid(),'Policy Second');"))
    h.sql(
        f"SELECT merchants.save_categorized_draft('{merchant.subject}',{second},1,'Policy Second','Aden','Main Street',(SELECT id FROM merchants.discovery_categories WHERE destination='stores' AND name_ar='البقالات والسوبر ماركت'),'submitted');"
        f"SELECT merchants.review_submission('{operator.subject}',{second},2,'publish','');"
        f"INSERT INTO finance.store_commission_publishers(person_id,store_id) VALUES ({op_id},{second});"
    )
    status, commission = h.call(
        f"/operator/stores/{store}/commission-policy", "PUT",
        {"commissionBps": 100, "revision": 0, "requestId": str(uuid.uuid4())}, operator.headers,
    )
    h.check("Synthetic commission is configured", status == 200 and commission["commissionBps"] == 100)
    status, appearance = h.call("/operator/appearance/apps/merchant", headers=operator.headers)
    h.check("Published appearance is available", status == 200)
    if postman:
        h.stage = "commission policy HTTP contract"
        run_collection(pathlib.Path(postman).resolve(), ROOT / "postman/collections/commission-policy",
                       ROOT / "backend/contracts/http/openapi.json", {
                           "baseUrl": h.url, "storeId": store, "tokenOperator": operator.token,
                           "tokenOrdinary": ordinary.token, "requestId": str(uuid.uuid4()),
                           "staleRequestId": str(uuid.uuid4()),
                       }, h.check)
    if browser:
        h.stage = "policy readback browser"
        result = subprocess.run(
            [os.environ.get("BTHWANI_NODE", "node"), str(ROOT / "tests/journeys/operator/policy-readback-browser.cjs")],
            input=json.dumps([h.url, [operator.email, operator.password], store, second, appearance["published"]["personalAllowed"]]),
            text=True, capture_output=True, timeout=90, env={**os.environ, "BTHWANI_WORKTREE": str(ROOT)},
        )
        if result.returncode:
            raise RuntimeError(redact_diagnostic(result.stderr[-3500:]))
        print(result.stdout.strip(), flush=True)
    status, commissions = h.call("/operator/commissions", headers=operator.headers)
    h.check("Finance owner retained the new commission",
            status == 200 and any(r["storeId"] == store and r["commissionBps"] == (400 if browser else 100) for r in commissions)
            and any(r["storeId"] == second and r["commissionBps"] == (150 if browser else 500) for r in commissions))
    status, updated = h.call("/operator/appearance/apps/merchant", headers=operator.headers)
    h.check("Appearance owner retained the published policy",
            status == 200 and updated["published"]["personalAllowed"] != appearance["published"]["personalAllowed"] if browser
            else status == 200 and updated == appearance)


def main():
    browser = os.environ.get("BTHWANI_BROWSER") == "1"
    postman = os.environ.get("BTHWANI_POSTMAN")
    if not browser and not postman:
        raise SystemExit("Set BTHWANI_BROWSER=1 or BTHWANI_POSTMAN for this journey.")
    started = time.monotonic()
    with RuntimeHarness(ROOT, tmpfs=True) as h:
        actors = [h.register_identity(i) for i in (1, 2, 3)]
        verify(h, *actors, people=(1, 2, 3), browser=browser, postman=postman)
        print(f"RESULT {h.checks} checks in {time.monotonic()-started:.2f}s", flush=True)


if __name__ == "__main__":
    main()
