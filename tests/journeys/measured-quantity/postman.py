"""Local-only measured offer, stock and return HTTP contract evidence."""
import json
import os
from pathlib import Path
import sys
import uuid

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tests/journeys/merchant-store-access/qualification"))
from postman_evidence import run_collection  # noqa: E402


def verify_postman(h, operator, merchant, customer, other, store_id, item_id, stock_command):
    if not os.environ.get("BTHWANI_POSTMAN"):
        return
    h.stage = "measured Postman contract"
    public = f"/public/stores/{store_id}/variable-offers?after=0"
    status, offers = h.call(public)
    h.check("Postman setup reads current measured offer", status == 200)
    offer = next(x for x in offers if x["itemId"] == item_id)
    stock_path = f"/stores/{store_id}/variable-offers/{item_id}/stock-commands"
    status, stock_receipt = h.call(stock_path, "POST", stock_command, merchant.headers)
    h.check("Postman setup reads exact original stock receipt", status == 200 and
            stock_receipt["receipt"]["requestId"] == stock_command["requestId"])
    quantity = {key: offer[key] for key in ("kind", "baseUnit", "basisBase", "rateMinor", "currency")}
    quantity.update(requestedBase=400, offerRevision=offer["revision"],
                    amountMinor=offer["rateMinor"] * 400 // offer["basisBase"])
    h.check("Postman setup has an exact measured price", quantity["amountMinor"] * quantity["basisBase"] ==
            quantity["rateMinor"] * quantity["requestedBase"])
    command = {"requestId": str(uuid.uuid4()), "storeId": store_id, "handoverMethod": "pickup",
               "centralPickup": {"name": "متجر القياس", "city": "Aden", "address": "Street"}, "items": [{"itemId": item_id, "quantity": 1, "measuredQuantity": quantity,
                          "expected": {"title": offer["title"], "unit": f"400 {offer['baseUnit']}",
                                       "priceMinor": quantity["amountMinor"], "currency": offer["currency"]}}]}
    headers = {**customer.headers, "X-BTHWANI-Measured-Quantity": "v1"}
    status, order = h.call("/orders", "POST", command, headers)
    h.check("Postman setup creates synthetic measured order", status == 200 and
            order["items"][0]["measuredQuantity"] == quantity)
    oid = order["id"]
    payment = {"requestId": str(uuid.uuid4()), "terms": {"revision": order["revision"],
               "totalMinor": order["totalMinor"], "currency": order["currency"]}}
    h.check("Postman setup funds synthetic order", h.call(f"/orders/{oid}/pay", "POST", payment, customer.headers)[0] == 200)
    for action, revision in (("accept", "1"), ("mark_ready", "2"), ("complete", "3")):
        h.check("Postman setup " + action, h.call(f"/stores/{store_id}/orders/{oid}/transition", "POST",
                {"action": action, "revision": revision}, merchant.headers)[0] == 200)
    h.check("Postman setup reports return", h.call(f"/orders/{oid}/after-delivery-review", "PUT",
            {"reason": "damaged_item"}, customer.headers)[0] == 200)
    h.check("Postman setup acknowledges return", h.call(f"/stores/{store_id}/orders/{oid}/after-delivery-review",
            "PUT", {"action": "acknowledge"}, merchant.headers)[0] == 200)
    h.check("Postman setup settles synthetic order", h.call(f"/operator/orders/{oid}/settle", "POST",
            headers=operator.headers)[0] == 200)

    def financial_state():
        return h.sql("SELECT md5(concat_ws('|',"
                     "(SELECT jsonb_agg(to_jsonb(s) ORDER BY id) FROM inventory.stock s),"
                     "(SELECT jsonb_agg(to_jsonb(r) ORDER BY order_id,stock_id) FROM inventory.reservations r),"
                     "(SELECT jsonb_agg(to_jsonb(j) ORDER BY id) FROM finance.journal_entries j),"
                     "(SELECT jsonb_agg(to_jsonb(p) ORDER BY id) FROM finance.postings p),"
                     "(SELECT count(*) FROM inventory.movements)))")

    status, current_offers = h.call(public)
    h.check("Postman setup reads current public revision after reservation", status == 200)
    current_offer = next(x for x in current_offers if x["itemId"] == item_id)
    before = financial_state()
    fixture = {"baseUrl": h.url, "storeId": store_id, "itemId": item_id, "orderId": oid,
               "tokenOperator": operator.token, "tokenMerchant": merchant.token,
               "tokenCustomer": customer.token, "tokenOther": other.token,
               "kind": quantity["kind"], "base": quantity["requestedBase"], "publicRevision": current_offer["revision"],
               "wrongBase": quantity["requestedBase"]-1, "stockId": stock_command["stockId"],
               "stockCommand": json.dumps(stock_command), "stockReceipt": json.dumps(stock_receipt),
               "changedStockCommand": json.dumps({**stock_command, "quantity": stock_command["quantity"]+1}),
               "quantity": json.dumps(quantity)}
    run_collection(Path(os.environ["BTHWANI_POSTMAN"]).resolve(),
                   ROOT / "tests/journeys/contract/measured-quantity",
                   ROOT / "backend/contracts/http/openapi.json", fixture, h.check)
    h.check("Postman replay and denied writes preserve stock and ledger", financial_state() == before)
    h.check("Postman records exactly one measured physical receipt", h.sql(
            f"SELECT count(*) FROM commerce.measured_return_receipts WHERE order_id={int(oid)} AND item_id={int(item_id)}") == "1")
    h.check("Postman records exactly one financial attestation", h.sql(
            f"SELECT count(*) FROM finance.return_evidence_attestations WHERE order_id={int(oid)} AND item_id={int(item_id)}") == "1")
