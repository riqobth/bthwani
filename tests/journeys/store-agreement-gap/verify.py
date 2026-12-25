"""HTTP and affected-role browser verification of a scheduled Store agreement gap."""
import json
import importlib.util
import os
import pathlib
import subprocess
import sys
import uuid
from contextlib import nullcontext
from unittest.mock import patch

ROOT = pathlib.Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tests/journeys/_shared"))
from harness import redact_diagnostic  # noqa: E402

# The common runner loads journeys with runpy and can already have a different
# journey's fixture_control module imported in the same interpreter.
control_spec = importlib.util.spec_from_file_location(
    "store_agreement_gap_fixture_control", pathlib.Path(__file__).with_name("fixture_control.py")
)
control_module = importlib.util.module_from_spec(control_spec)
control_spec.loader.exec_module(control_module)
agreement_controls = control_module.agreement_controls


def verify(h, merchant, customer, operator, foreign, store_id, item_id, area_id):
    h.stage = "Store agreement gap setup"
    store_id, item_id, area_id = (int(value) for value in (store_id, item_id, area_id))
    merchant_subject = str(uuid.UUID(merchant.subject))
    operator_subject = str(uuid.UUID(operator.subject))
    merchant_id = int(h.sql(f"SELECT person_id FROM identity.identity_links WHERE provider_subject='{merchant_subject}'"))
    operator_id = int(h.sql(f"SELECT person_id FROM identity.identity_links WHERE provider_subject='{operator_subject}'"))
    free_id = int(h.sql(
        f"SELECT catalog.create_item('{merchant_subject}'::uuid,{store_id},gen_random_uuid(),"
        "'عينة اتفاقية مجانية','قطعة',0,'YER',5,true)"
    ))
    foreign_subject = str(uuid.UUID(foreign.subject))
    draft_id = int(h.sql(
        f"SELECT merchants.create_draft('{foreign_subject}'::uuid,gen_random_uuid(),'Agreement gap draft')"
    ))
    future, current = str(uuid.uuid4()), str(uuid.uuid4())
    h.sql(
        "INSERT INTO finance.store_agreement_versions"
        "(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope) VALUES "
        f"('{current}',{store_id},'YER',500,'order_total','platform','wallet','truncate_minor',"
        "tstzrange(now()-interval '1 day',now()+interval '1 day','[)'),'synthetic_preview'),"
        f"('{future}',{store_id},'YER',600,'order_total','platform','wallet','truncate_minor',"
        "tstzrange(now()+interval '1 day',now()+interval '2 days','[)'),'synthetic_preview')"
    )
    consent_path = lambda version: f"/stores/{store_id}/agreement-versions/{version}/consent"
    for version in (current, future):
        status, receipt = h.call(consent_path(version), "POST", None, merchant.headers)
        h.check("Owner consents to synthetic agreement " + version, status == 200 and receipt["versionId"] == version)
        h.check("Foreign owner cannot consent", h.call(consent_path(version), "POST", None, foreign.headers)[0] == 404)
    h.sql(
        "INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref) "
        "SELECT version_id,person_id,"
        f"{operator_id},gen_random_uuid() FROM finance.agreement_consents WHERE version_id IN ('{current}','{future}')"
    )

    readiness = lambda currency: f"/public/stores/{store_id}/checkout-payment-readiness?currency={currency}"
    owner_path = f"/stores/{store_id}/agreement-readiness"
    public_state = lambda currency, state: h.call(readiness(currency)) == (
        200, {"storeId": store_id, "currency": currency, "state": state}
    )
    h.check("Unscheduled drafts leave public wallet fallback available", public_state("YER", "wallet"))
    h.check("Owner sees no blocker before scheduling", h.call(owner_path, headers=merchant.headers) ==
            (200, {"storeId": store_id, "gapCurrencies": []}))
    h.check("Owner readiness requires authentication", h.call(owner_path)[0] == 401)
    for identity in (customer, operator, foreign):
        h.check("Other identities cannot read owner readiness", h.call(owner_path, headers=identity.headers)[0] == 404)
    for bad in ("", "yer", "YER&currency=USD", "YER&extra=1"):
        h.check("Malformed or ambiguous currency is rejected", h.call(readiness(bad))[0] == 400)
    for target in (draft_id, 9007199254740991):
        h.check("Unpublished and missing stores are indistinguishable",
                h.call(f"/public/stores/{target}/checkout-payment-readiness?currency=YER")[0] == 404)
        h.check("Unpublished and missing owner views are unavailable",
                h.call(f"/stores/{target}/agreement-readiness", headers=merchant.headers)[0] == 404)
    h.check("Even the owner cannot read readiness for an unpublished Store",
            h.call(f"/stores/{draft_id}/agreement-readiness", headers=foreign.headers)[0] == 404)

    def postman(phase, state, gaps):
        if not os.environ.get("BTHWANI_POSTMAN"):
            return
        sys.path.insert(0, str(ROOT / "tests/journeys/merchant-store-access/qualification"))
        from postman_evidence import run_collection
        evidence = os.environ.get("BTHWANI_POSTMAN_EVIDENCE_DIR")
        scope = patch.dict(os.environ, {"BTHWANI_POSTMAN_EVIDENCE_DIR": str(pathlib.Path(evidence) / phase)}) if evidence else nullcontext()
        fixture = {"baseUrl": h.url, "storeId": store_id, "draftId": draft_id,
                   "tokenMerchant": merchant.token, "tokenForeign": foreign.token,
                   "expectedState": state, "expectedGaps": json.dumps(gaps)}
        with scope:
            run_collection(pathlib.Path(os.environ["BTHWANI_POSTMAN"]).resolve(),
                           ROOT / "tests/journeys/contract/store-agreement-gap",
                           ROOT / "backend/contracts/http/openapi.json", fixture, h.check)

    postman("unscheduled", "wallet", [])

    def item_snapshot(target):
        return json.loads(h.sql(
            "SELECT jsonb_build_object('title',title,'unit',unit,'priceMinor',price_minor,'currency',currency) "
            f"FROM catalog.public_store_items WHERE id={target} AND store_id={store_id}"
        ))

    def order_request(target):
        return {"requestId": str(uuid.uuid4()), "storeId": store_id, "handoverMethod": "pickup",
                "items": [{"itemId": target, "quantity": 1, "expected": item_snapshot(target)}]}

    old_request = order_request(item_id)
    status, old_order = h.call("/orders", "POST", old_request, customer.headers)
    h.check("Existing order created before scheduling", status == 200)
    old_id = int(old_order["id"])
    old_terms = h.sql(f"SELECT to_jsonb(t) FROM finance.order_commission_terms t WHERE order_id={old_id}")
    h.check("Existing order captured fallback terms", json.loads(old_terms)["agreement_version_id"] is None)
    paid_request, free_request = order_request(item_id), order_request(free_id)

    def effects():
        return h.sql(
            "SELECT jsonb_build_object("
            "'orders',(SELECT count(*) FROM commerce.orders),"
            "'stock',(SELECT jsonb_agg(to_jsonb(s) ORDER BY s.id) FROM inventory.stock s),"
            "'reservations',(SELECT jsonb_agg(to_jsonb(r) ORDER BY r.order_id,r.stock_id) FROM inventory.reservations r),"
            "'movements',(SELECT count(*) FROM inventory.movements),"
            "'journal',(SELECT count(*) FROM finance.journal_entries),"
            "'postings',(SELECT count(*) FROM finance.postings),"
            "'terms',(SELECT jsonb_agg(to_jsonb(t) ORDER BY t.order_id) FROM finance.order_commission_terms t))"
        )

    def on_gap():
        h.check("Scheduled future agreement opens public gap with minimal projection", public_state("YER", "agreement_gap"))
        h.check("Unscheduled currency retains fallback", public_state("USD", "wallet"))
        h.check("Owner sees only scoped gap", h.call(owner_path, headers=merchant.headers) ==
                (200, {"storeId": store_id, "gapCurrencies": ["YER"]}))
        before = effects()
        h.check("Historical order remains replayable during gap", h.call("/orders", "POST", old_request, customer.headers) == (200, old_order))
        changed_replay = {**old_request, "items": [{**old_request["items"][0], "quantity": 2}]}
        h.check("Historical request identity cannot authorize a changed order",
                h.call("/orders", "POST", changed_replay, customer.headers)[0] == 409)
        # Use a second linked identity with no pending checkout attempt. The
        # browser may already have saved one for this Store, so its guard would
        # otherwise reject these requests before Finance evaluates the gap.
        for request in (paid_request, free_request):
            h.check("New checkout is denied during gap including free pickup",
                    h.call("/orders", "POST", request, foreign.headers)[0] == 409)
        h.check("Denied checkout and replay leave stock, orders, ledger and terms unchanged", effects() == before)
        h.check("Existing order terms remain unchanged", h.sql(
            f"SELECT to_jsonb(t) FROM finance.order_commission_terms t WHERE order_id={old_id}"
        ) == old_terms)
        postman("gap", "agreement_gap", ["YER"])

    with agreement_controls(h, store_id, merchant_id, operator_id, future, current, on_gap) as (control, apply):
        if os.environ.get("BTHWANI_BROWSER") == "1":
            h.stage = "Store agreement gap browser"
            result = subprocess.run(
                [os.environ.get("BTHWANI_NODE", "node"), str(ROOT / "tests/journeys/store-agreement-gap/browser.cjs")],
                input=json.dumps([h.url, [customer.email, customer.password], [merchant.email, merchant.password],
                                  [foreign.email, foreign.password],
                                  store_id, item_id, free_id, area_id, control, future, current]),
                text=True, timeout=240, capture_output=True, check=False,
                env={**os.environ, "BTHWANI_WORKTREE": str(pathlib.Path(os.environ.get("BTHWANI_WORKTREE", ROOT)).resolve())},
            )
            if result.returncode:
                raise RuntimeError(redact_diagnostic(result.stderr[-4000:]))
            receipts = [line for line in result.stdout.splitlines() if line.startswith("{")]
            receipt = json.loads(receipts[-1]) if receipts else {}
            h.check("Customer and Merchant browser recovery verified", receipt.get("recoveryVerified") is True)
            restored_order_id = int(receipt["orderId"])
        else:
            apply("activate-future")
            apply("activate-current")
            status, restored_order = h.call("/orders", "POST", order_request(item_id), customer.headers)
            h.check("Checkout resumes after effective agreement activation", status == 200)
            restored_order_id = int(restored_order["id"])

    h.check("Current effective agreement restores public readiness", public_state("YER", "wallet"))
    h.check("Owner blocker clears after recovery", h.call(owner_path, headers=merchant.headers) ==
            (200, {"storeId": store_id, "gapCurrencies": []}))
    postman("recovered", "wallet", [])
    for request in (paid_request, free_request):
        status, order = h.call("/orders", "POST", request, foreign.headers)
        h.check("Previously denied checkout succeeds after recovery", status == 200 and order["id"] > 0)
    h.check("Recovered checkout captured current immutable version", h.sql(
        f"SELECT agreement_version_id FROM finance.order_commission_terms WHERE order_id={restored_order_id}"
    ) == current)
    h.check("Historical order terms survive recovery", h.sql(
        f"SELECT to_jsonb(t) FROM finance.order_commission_terms t WHERE order_id={old_id}"
    ) == old_terms)
