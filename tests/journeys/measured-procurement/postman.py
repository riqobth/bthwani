"""Run the saved procurement HTTP contract against synthetic local data."""
import json
import os
from pathlib import Path
import sys
import uuid

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tests/journeys/merchant-store-access/qualification"))
from postman_evidence import run_collection  # noqa: E402


def verify_postman(h, merchant, other, store, item, initial, commands):
    h.stage = "measured procurement Postman"
    seed = {**initial, "requestId": str(uuid.uuid4())}
    status, result = h.call(commands, "POST", seed, merchant.headers)
    h.check("Postman seed creates an order", status == 200)
    order = result["receipt"]["id"]
    create = {**initial, "requestId": str(uuid.uuid4())}
    receive = {"action": "receive", "kind": "mass", "requestId": str(uuid.uuid4()),
               "stockId": initial["stockId"], "orderId": order, "quantity": 300,
               "reference": "postman-delivery", "branchId": None}
    reject = {"action": "reject", "kind": "mass", "requestId": str(uuid.uuid4()),
              "stockId": initial["stockId"], "orderId": order, "quantity": 100,
              "reference": "postman-reject", "reason": "damaged"}
    cancel = {"action": "cancel", "kind": "mass", "requestId": str(uuid.uuid4()),
              "stockId": initial["stockId"], "orderId": order, "quantity": 700}
    fixture = {"baseUrl": h.url, "storeId": store, "itemId": item, "orderId": order,
               "tokenMerchant": merchant.token, "tokenOther": other.token}
    for key, value in {"create": create, "changed": {**create, "quantity": 999},
                       "receive": receive, "reject": reject, "cancel": cancel}.items():
        fixture[key] = json.dumps(value)
    run_collection(Path(os.environ["BTHWANI_POSTMAN"]).resolve(),
                   ROOT / "tests/journeys/contract/measured-procurement",
                   ROOT / "backend/contracts/http/openapi.json", fixture, h.check)
    h.check("Postman creates one additional order", h.sql(
        f"SELECT count(*) FROM inventory.purchase_orders WHERE request_id='{create['requestId']}'") == "1")
    h.check("Postman records one receipt and the exact cancellation", h.sql(
        f"SELECT quantity FROM inventory.stock_receipts WHERE request_id='{receive['requestId']}'") == "300"
        and h.sql(f"SELECT quantity FROM inventory.purchase_order_cancellations WHERE order_id='{order}'") == "700")
