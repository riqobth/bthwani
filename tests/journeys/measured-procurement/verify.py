"""Qualify measured supplier purchases through the real API and Merchant Web."""
import json
import os
from pathlib import Path
import runpy
import subprocess
import sys
import uuid

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tests/journeys/_shared"))
from harness import RuntimeHarness, redact_diagnostic  # noqa: E402


def uid():
    return str(uuid.uuid4())


def verify(h, operator, merchant, customer, other):
    h.stage = "measured procurement fixture"
    op, owner, foreign = (str(uuid.UUID(a.subject)) for a in (operator, merchant, other))
    h.sql("INSERT INTO identity.people(id) VALUES (19832901),(19832902),(19832903);"
          "INSERT INTO identity.identity_links(provider_subject,person_id) VALUES "
          f"('{op}',19832901),('{owner}',19832902),('{foreign}',19832903);"
          "INSERT INTO operators.operators(id,person_id,state) VALUES(19832901,19832901,'active');"
          "INSERT INTO merchants.merchants(id,person_id,state) VALUES(19832902,19832902,'active');")
    city = int(h.sql(f"SELECT geography.create_city('{op}','YE','Procurement city')"))
    area = int(h.sql(f"SELECT geography.create_service_area('{op}',{city},'Procurement area')"))
    store = int(h.sql(f"SELECT merchants.create_draft('{owner}',gen_random_uuid(),'متجر المشتريات')"))
    h.check("Store submitted", h.sql(f"SELECT merchants.save_draft('{owner}',{store},1,"
                                    "'متجر المشتريات','Aden','Street','Grocery','submitted')") == "2")
    h.check("Store published", h.sql(f"SELECT merchants.review_submission('{op}',{store},2,'publish','')") == "3")
    branch = uid()
    h.sql(f"SELECT merchants.save_store_branch('{owner}',{store},'{branch}',0,'فرع الاستلام','Street',{area},true)")
    product = json.loads(h.sql(f"SELECT catalog.save_shared_product('{op}',0,0,'أرز المشتريات','','Bulk','{{}}','')"))
    ui_product = json.loads(h.sql(f"SELECT catalog.save_shared_product('{op}',0,0,'أرز واجهة المشتريات','','Bulk','{{}}','')"))
    offer = json.loads(h.sql(f"SELECT catalog.create_variable_sale_offer('{owner}',{store},{product['variantId']},"
                             "gen_random_uuid(),'mass',100,'YER',2000,true)"))
    ui_offer = json.loads(h.sql(f"SELECT catalog.create_variable_sale_offer('{owner}',{store},{ui_product['variantId']},"
                                "gen_random_uuid(),'mass',100,'YER',2000,true)"))
    supplier = json.loads(h.sql(f"SELECT inventory.create_supplier('{owner}',{store},gen_random_uuid(),'مورد المشتريات')"))
    item = offer["itemId"]
    base = f"/stores/{store}/variable-offers/{item}"

    def call(path, method="GET", body=None, actor=merchant):
        return h.call(path, method, body, actor.headers if actor else {})

    basis = json.loads(h.sql(f"SELECT inventory.replenishment_evidence('{owner}',{store},{item})"))
    create = {"action": "create", "kind": "mass", "requestId": uid(), "stockId": basis["stockId"],
              "supplierId": supplier["id"], "supplier": "مورد المشتريات", "unitEpoch": basis["unitEpoch"], "quantity": 1000}
    commands = base + "/purchase-commands"
    h.check("Unauthenticated procurement denied", call(commands, "POST", create, None)[0] == 401)
    h.check("Foreign procurement denied", call(commands, "POST", create, other)[0] == 404)
    status, order = call(commands, "POST", create)
    h.check("Measured purchase created", status == 200 and order["receipt"]["supplierId"] == supplier["id"])
    order_id = order["receipt"]["id"]
    h.check("Create replays exact result", call(commands, "POST", create) == (200, order))
    h.check("Changed create conflicts", call(commands, "POST", {**create, "quantity": 999})[0] == 409)
    h.check("Wrong kind denied", call(commands, "POST", {**create, "requestId": uid(), "kind": "volume"})[0] == 404)
    receive = {"action": "receive_lot", "kind": "mass", "requestId": uid(), "stockId": basis["stockId"],
               "orderId": order_id, "quantity": 300, "reference": "delivery-1", "branchId": branch,
               "lotCode": "LOT-1", "expiresOn": None}
    status, received = call(commands, "POST", receive)
    h.check("Partial receipt reaches selected branch and lot", status == 200 and
            received["receipt"]["receipt"]["branchId"] == branch and received["receipt"]["lot"]["lotCode"] == "LOT-1")
    h.check("Receipt replay is stable", call(commands, "POST", receive) == (200, received))
    h.check("Changed receipt conflicts", call(commands, "POST", {**receive, "quantity": 301})[0] == 409)
    h.check("Overreceipt rejected", call(commands, "POST", {**receive, "requestId": uid(), "quantity": 701})[0] == 409)
    reject = {"action": "reject", "kind": "mass", "requestId": uid(), "stockId": basis["stockId"],
              "orderId": order_id, "quantity": 100, "reference": "delivery-2", "reason": "damaged"}
    status, rejected = call(commands, "POST", reject)
    h.check("Rejection records evidence without stock", status == 200 and rejected["receipt"]["quantity"] == 100)
    h.check("Rejection replays", call(commands, "POST", reject) == (200, rejected))
    cancel = {"action": "cancel", "kind": "mass", "requestId": uid(), "stockId": basis["stockId"],
              "orderId": order_id, "quantity": 700}
    status, cancelled = call(commands, "POST", cancel)
    h.check("Cancellation records exact remainder", status == 200 and cancelled["receipt"]["cancelled"] == 700)
    h.check("Cancellation replays", call(commands, "POST", cancel) == (200, cancelled))
    for view in ("orders", "lots", "receipts", "rejections"):
        suffix = f"/purchases?kind=mass&view={view}" + (f"&orderId={order_id}" if view in ("receipts", "rejections") else "")
        status, page = call(base + suffix)
        h.check("Read " + view, status == 200 and page["view"] == view and len(page["records"]) == 1)
        h.check("Foreign " + view + " denied", call(base + suffix, actor=other)[0] == 404)
    h.check("One branch stock movement for receipt", h.sql(
        f"SELECT count(*) FROM inventory.stock_receipts WHERE request_id='{receive['requestId']}' AND quantity=300") == "1")
    h.check("Legacy purchase history excludes measured order", h.sql(
        f"SELECT inventory.purchase_order_page('{owner}',{store},{item},NULL)") == "404")
    if os.environ.get("BTHWANI_POSTMAN"):
        runpy.run_path(str(Path(__file__).with_name("postman.py")))["verify_postman"](
            h, merchant, other, store, item, create, commands)
    if os.environ.get("BTHWANI_BROWSER") == "1":
        h.stage = "measured procurement browser"
        result = subprocess.run(
            [os.environ.get("BTHWANI_NODE", "node"), str(Path(__file__).with_name("browser.cjs"))],
            input=json.dumps([h.url, [merchant.email, merchant.password], store, ui_offer["itemId"],
                              "متجر المشتريات", "فرع الاستلام"]),
            text=True, timeout=240, capture_output=True, check=False,
            env={**os.environ, "BTHWANI_WORKTREE": str(Path(os.environ.get("BTHWANI_WORKTREE", ROOT)).resolve())})
        if result.returncode:
            raise RuntimeError(redact_diagnostic(result.stderr[-5000:]))
        receipt = json.loads([line for line in result.stdout.splitlines() if line.startswith("{")][-1])
        h.check("Browser recovery creates one purchase", h.sql(
            f"SELECT count(*) FROM inventory.purchase_orders WHERE request_id='{receipt['requestId']}'") == "1")
        h.check("Browser records one partial branch receipt", h.sql(
            f"SELECT count(*) FROM inventory.purchase_order_receipts l JOIN inventory.stock_receipts r "
            f"ON r.request_id=l.receipt_id WHERE l.order_id='{receipt['orderId']}' "
            f"AND r.receipt->>'branchId'='{branch}' AND r.quantity=300") == "1")
        h.check("Browser cancels only the remainder", h.sql(
            f"SELECT quantity FROM inventory.purchase_order_cancellations WHERE order_id='{receipt['orderId']}'") == "700")
        h.check("Browser records rejection without extra receipt", h.sql(
            f"SELECT count(*) FROM inventory.purchase_delivery_rejections WHERE order_id='{receipt['orderId']}'") == "1")
        h.check("Browser manages supplier admission", h.sql(
            f"SELECT count(*) FROM inventory.suppliers WHERE store_id={store} AND name='مورد إضافي' AND active") == "1")
    print("PASS measured procurement qualification", flush=True)


if __name__ == "__main__":
    with RuntimeHarness(Path(os.environ.get("BTHWANI_WORKTREE", ROOT)).resolve(), tmpfs=True) as harness:
        verify(harness, *(harness.register_identity(i) for i in range(1, 5)))
