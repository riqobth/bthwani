"""Browser qualification of measured physical receipt and full synthetic refund."""
import json
import os
from pathlib import Path
import subprocess
import sys
import uuid

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tests/journeys/_shared"))
from harness import redact_diagnostic  # noqa: E402


def verify_return_browser(h, operator, merchant, customer, store_id, item_id, store_name="متجر القياس"):
    if os.environ.get("BTHWANI_BROWSER") != "1":
        return
    h.stage = "measured return browser setup"
    op_subject = str(uuid.UUID(operator.subject))
    merchant_subject = str(uuid.UUID(merchant.subject))
    op_person = int(h.sql(f"SELECT person_id FROM identity.identity_links WHERE provider_subject='{op_subject}'"))
    merchant_person = int(h.sql(f"SELECT person_id FROM identity.identity_links WHERE provider_subject='{merchant_subject}'"))
    # The refund owner requires a captured synthetic-preview agreement. This
    # fixture is installed only after the other measured journey checks.
    h.check("Measured return fixture has no scheduled agreement", h.sql(
        f"SELECT count(*) FROM finance.agreement_activations WHERE store_id={int(store_id)} AND currency='YER'") == "0")
    agreement = str(uuid.uuid4())
    h.sql(f"""INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,
       collector,payment_mode,rounding,effective,scope)
       VALUES ('{agreement}',{int(store_id)},'YER',500,'order_total','platform','wallet','truncate_minor',
         tstzrange(now()-interval '1 hour',now()+interval '1 day','[)'),'synthetic_preview');
       INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref)
       VALUES ('{agreement}',{merchant_person},gen_random_uuid());
       INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
       VALUES ('{agreement}',{merchant_person},{op_person},gen_random_uuid());
       INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
       SELECT id,store_id,currency,effective,{op_person},gen_random_uuid()
       FROM finance.store_agreement_versions WHERE id='{agreement}';
       INSERT INTO finance.synthetic_refund_approvers(person_id,enabled) VALUES ({op_person},true)
       ON CONFLICT(person_id) DO NOTHING;""")
    status, offers = h.call(f"/public/stores/{int(store_id)}/variable-offers?after=0")
    h.check("Measured return setup reads current offer", status == 200)
    offer = next(x for x in offers if x["itemId"] == item_id)
    quantity = {k: offer[k] for k in ("kind", "baseUnit", "basisBase", "rateMinor", "currency")}
    quantity.update(requestedBase=400, offerRevision=offer["revision"],
                    amountMinor=offer["rateMinor"] * 400 // offer["basisBase"])
    h.check("Measured return setup uses exact price", quantity["amountMinor"] * quantity["basisBase"] ==
            quantity["rateMinor"] * quantity["requestedBase"])
    command = {"requestId": str(uuid.uuid4()), "storeId": store_id, "handoverMethod": "pickup",
               "centralPickup": {"name": "متجر القياس", "city": "Aden", "address": "Street"}, "items": [{"itemId": item_id, "quantity": 1, "measuredQuantity": quantity,
                          "expected": {"title": offer["title"], "unit": f"400 {offer['baseUnit']}",
                                       "priceMinor": quantity["amountMinor"], "currency": quantity["currency"]}}]}
    status, order = h.call("/orders", "POST", command,
                           {**customer.headers, "X-BTHWANI-Measured-Quantity": "v1"})
    h.check("Measured return setup creates reviewed order", status == 200 and order["items"][0]["measuredQuantity"] == quantity)
    oid = order["id"]
    payment = {"requestId": str(uuid.uuid4()), "terms": {"revision": order["revision"],
               "totalMinor": order["totalMinor"], "currency": order["currency"]}}
    h.check("Measured return setup pays order", h.call(f"/orders/{oid}/pay", "POST", payment, customer.headers)[0] == 200)
    for action, revision in (("accept", "1"), ("mark_ready", "2"), ("complete", "3")):
        h.check("Measured return setup " + action, h.call(f"/stores/{store_id}/orders/{oid}/transition", "POST",
                {"action": action, "revision": revision}, merchant.headers)[0] == 200)
    h.check("Measured return setup reports", h.call(f"/orders/{oid}/after-delivery-review", "PUT",
            {"reason": "damaged_item"}, customer.headers)[0] == 200)
    h.check("Measured return setup acknowledges", h.call(f"/stores/{store_id}/orders/{oid}/after-delivery-review", "PUT",
            {"action": "acknowledge"}, merchant.headers)[0] == 200)
    h.check("Measured return setup settles", h.call(f"/operator/orders/{oid}/settle", "POST", headers=operator.headers)[0] == 200)
    amounts = {"platformMinor": quantity["amountMinor"] * 500 // 10000}
    amounts["merchantMinor"] = quantity["amountMinor"] - amounts["platformMinor"]
    h.stage = "measured return browser"
    result = subprocess.run(
        [os.environ.get("BTHWANI_NODE", "node"), str(ROOT / "tests/journeys/measured-quantity/return-browser.cjs")],
        input=json.dumps([h.url, [merchant.email, merchant.password], [operator.email, operator.password],
                          oid, item_id, store_id, store_name, offer["title"], quantity, amounts]),
        text=True, capture_output=True, timeout=240, check=False,
        env={**os.environ, "BTHWANI_WORKTREE": str(Path(os.environ.get("BTHWANI_WORKTREE", ROOT)).resolve())},
    )
    if result.returncode:
        raise RuntimeError(redact_diagnostic(result.stderr[-5000:]))
    rows = [line for line in result.stdout.splitlines() if line.startswith("{")]
    receipt = json.loads(rows[-1]) if rows else {}
    h.check("Measured return browser recovered each write once", receipt == {
        "receiptWrites": 2, "attestWrites": 1, "refundWrites": 1, "refundVerified": True})
    physical = json.loads(h.sql(
        f"SELECT jsonb_build_object('kind',kind,'receivedBase',received_base) "
        f"FROM commerce.measured_return_receipts WHERE order_id={int(oid)} AND item_id={int(item_id)}"))
    h.check("Measured browser records exact physical receipt", physical == {
        "kind": quantity["kind"], "receivedBase": quantity["requestedBase"]})
    proof = json.loads(h.sql(
        f"SELECT snapshot->'measured' FROM finance.return_evidence_attestations "
        f"WHERE order_id={int(oid)} AND item_id={int(item_id)}"))
    h.check("Measured browser attests the complete price proof", proof == quantity)
    refund = json.loads(h.sql(
        f"SELECT jsonb_build_object('amount',amount_minor,'merchant',merchant_minor,'platform',platform_minor,"
        f"'entry',refund_entry_id) FROM finance.inspected_wallet_refunds "
        f"WHERE order_id={int(oid)} AND item_id={int(item_id)}"))
    h.check("Measured browser records exact full refund", refund["amount"] == quantity["amountMinor"] and
            refund["merchant"] == amounts["merchantMinor"] and refund["platform"] == amounts["platformMinor"])
    h.check("Measured browser refund is one balanced journal", h.sql(
        f"SELECT count(*)||':'||coalesce(sum(p.amount_minor),0) FROM finance.journal_entries j "
        f"JOIN finance.postings p ON p.entry_id=j.id WHERE j.id={int(refund['entry'])} "
        "GROUP BY j.id") in ("3:0", "2:0") and h.sql(
        f"SELECT count(*) FROM finance.journal_entries WHERE reference_type='order_refund' AND reference_id={int(oid)}") == "1")
