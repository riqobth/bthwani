"""Qualify typed measured offers and their consumers against an isolated product runtime."""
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
    h.stage = "measured quantity fixture"
    op, owner, buyer, foreign = [str(uuid.UUID(a.subject)) for a in (operator, merchant, customer, other)]
    h.sql(
        "INSERT INTO identity.people(id) VALUES (19832601),(19832602),(19832603),(19832604);"
        "INSERT INTO identity.identity_links(provider_subject,person_id) VALUES "
        f"('{op}',19832601),('{owner}',19832602),('{buyer}',19832603),('{foreign}',19832604);"
        "INSERT INTO operators.operators(id,person_id,state) VALUES(19832601,19832601,'active');"
        "INSERT INTO merchants.merchants(id,person_id,state) VALUES(19832602,19832602,'active');"
    )
    city = int(h.sql(f"SELECT geography.create_city('{op}','YE','Measured city')"))
    area = int(h.sql(f"SELECT geography.create_service_area('{op}',{city},'Measured area')"))
    store = int(h.sql(f"SELECT merchants.create_draft('{owner}',gen_random_uuid(),'متجر القياس')"))
    category = int(h.sql("SELECT id FROM merchants.discovery_categories WHERE destination='stores' AND name_ar='البقالات والسوبر ماركت'"))
    h.check("Store submitted", h.sql(
        f"SELECT merchants.save_categorized_draft('{owner}',{store},1,'متجر القياس','Aden','Street',{category},'submitted')") == "2")
    h.check("Store published", h.sql(f"SELECT merchants.review_submission('{op}',{store},2,'publish','')") == "3")
    h.check("Pickup enabled", h.sql(
        f"SELECT merchants.set_store_availability('{owner}',{store},1,true,'',true,true,next_service_area_ids=>ARRAY[{area}]::bigint[])") == "2")
    product_category = int(h.sql("SELECT id FROM catalog.product_categories WHERE active AND name_ar='الحبوب والبقول'"))
    product = json.loads(h.sql(f"SELECT catalog.create_categorized_shared_product('{op}',gen_random_uuid(),{product_category},'أرز القياس','Synthetic','Bulk','{{}}','00000000000017')"))
    ui_product = json.loads(h.sql(f"SELECT catalog.create_categorized_shared_product('{op}',gen_random_uuid(),{product_category},'أرز واجهة القياس','Synthetic','Bulk','{{}}','')"))
    h.check("Synthetic wallet funded", int(h.sql(f"SELECT finance.credit_customer_wallet('{op}',19832603,gen_random_uuid(),100000,'YER')")) > 0)

    def call(path, method="GET", body=None, actor=None, measured=False):
        headers = dict(actor.headers) if actor else {}
        if measured:
            headers["X-BTHWANI-Measured-Quantity"] = "v1"
        return h.call(path, method, body, headers)

    base = f"/stores/{store}/variable-offers"
    public = f"/public/stores/{store}/variable-offers"
    create = {"requestId": uid(), "variantId": product["variantId"], "kind": "mass",
              "rateMinor": 2500, "currency": "YER", "availableBase": 2000, "available": True}
    h.check("Owner write requires authentication", call(base, "POST", create)[0] == 401)
    h.check("Customer cannot create offers", call(base, "POST", create, customer)[0] == 404)
    status, receipt = call(base, "POST", create, merchant)
    h.check("Typed offer created", status == 200 and receipt["variantId"] == product["variantId"])
    item = receipt["itemId"]
    status, owned_offers = call(base + "?after=0", actor=merchant)
    h.check("Owner list reads the created typed offer", status == 200 and len(owned_offers) == 1 and
            owned_offers[0]["itemId"] == item and owned_offers[0]["stockId"])
    h.check("Creation replay is stable", call(base, "POST", create, merchant) == (200, receipt))
    h.check("Changed creation conflicts", call(base, "POST", {**create, "rateMinor": 2501}, merchant)[0] == 409)
    h.check("Foreign owner cannot list", call(base + "?after=0", actor=other)[0] == 404)
    status, offers = call(public + "?after=0")
    h.check("Public typed offer is exact", status == 200 and len(offers) == 1 and
            offers[0]["itemId"] == item and offers[0]["baseUnit"] == "غ" and offers[0]["centralAvailableBase"] == 2000)
    offer = offers[0]
    h.check("Public code lookup is typed", call(public + "?after=0&gtin=00000000000017") == (200, offers))
    h.check("Malformed barcode rejected", call(public + "?after=0&gtin=00000000000018")[0] == 400)
    h.check("Legacy catalogue excludes measured stock",
            h.sql(f"SELECT count(*) FROM catalog.public_store_items WHERE id={item}") == "0")
    h.check("Marketplace excludes stores without consent",
            call("/public/marketplace/variable-offers?gtin=00000000000017&after=0")[1] == [])
    h.check("Marketplace consent recorded", int(h.sql(f"SELECT merchants.set_marketplace_consent('{owner}',{store},1,true)")) > 0)
    h.check("Consenting marketplace exposes typed barcode offer",
            call("/public/marketplace/variable-offers?gtin=00000000000017&after=0") == (200, offers))
    owner_path = f"{base}/{item}"
    stock_path = owner_path + "/stock"
    status, stock = call(stock_path, actor=merchant)
    h.check("Owner reads typed stock and count basis", status == 200 and
            stock["locations"]["kind"] == "mass" and stock["countPage"]["unit"] == "غ")
    stock_id = stock["locations"]["stockId"]
    h.check("Foreign stock read denied", call(stock_path, actor=other)[0] == 404)
    command = {"action": "receive", "kind": "mass", "requestId": uid(), "stockId": stock_id,
               "quantity": 100, "reference": "Synthetic measured delivery"}
    status, received = call(stock_path + "-commands", "POST", command, merchant)
    h.check("Typed stock receipt records base units", status == 200 and received["receipt"]["quantity"] == 100)
    h.check("Stock receipt replays exactly", call(stock_path + "-commands", "POST", command, merchant) == (200, received))
    h.check("Changed stock receipt conflicts",
            call(stock_path + "-commands", "POST", {**command, "quantity": 101}, merchant)[0] == 409)
    h.check("Wrong measurement kind denied",
            call(stock_path + "-commands", "POST", {**command, "requestId": uid(), "kind": "volume"}, merchant)[0] == 404)
    # Physical stock movements do not change the reviewed commercial terms.
    status, refreshed = call(public + "?after=0")
    h.check("Stock receipt preserves reviewed offer terms",
            status == 200 and refreshed[0]["revision"] == offer["revision"])
    offer = refreshed[0]
    quantity = {"kind": "mass", "baseUnit": "غ", "basisBase": 1000, "requestedBase": 400,
                "rateMinor": 2500, "currency": "YER", "offerRevision": offer["revision"], "amountMinor": 1000}
    order = {"requestId": uid(), "storeId": store, "handoverMethod": "pickup",
             "centralPickup": {"name": "متجر القياس", "city": "Aden", "address": "Street"}, "items": [
        {"itemId": item, "quantity": 1, "expected": {"title": offer["title"], "unit": "400 غ",
         "priceMinor": 1000, "currency": "YER"}, "measuredQuantity": quantity}]}
    h.check("Legacy checkout cannot accept a measured request", call("/orders", "POST", order, customer)[0] == 400)
    invalid = {**order, "requestId": uid(), "items": [{**order["items"][0], "measuredQuantity": {**quantity, "amountMinor": 999}}]}
    h.check("Altered amount rejected", call("/orders", "POST", invalid, customer, True)[0] == 400)
    status, saved = call("/orders", "POST", order, customer, True)
    if status != 200:
        raise AssertionError(f"Measured checkout returned HTTP {status}")
    h.check("Measured order captures exact quantity and price", status == 200 and saved["totalMinor"] == 1000 and
            saved["items"][0]["measuredQuantity"] == quantity)
    oid = saved["id"]
    h.check("Measured order replays", call("/orders", "POST", order, customer, True) == (200, saved))
    h.check("Physical reservation uses grams", h.sql(
        f"SELECT quantity FROM inventory.reservations WHERE order_id={oid} AND stock_id='{stock_id}'") == "400")
    h.check("Measured order cancelled", call(f"/orders/{oid}/cancel", "POST", {"revision": saved["revision"]}, customer, True)[0] == 200)
    h.check("Cancellation releases exact physical units once", h.sql(
        f"SELECT state||':'||quantity FROM inventory.reservations WHERE order_id={oid} AND stock_id='{stock_id}'") == "released:400")
    if os.environ.get("BTHWANI_POSTMAN"):
        runpy.run_path(str(Path(__file__).with_name("postman.py")))["verify_postman"](
            h, operator, merchant, customer, other, store, item, command)
    if os.environ.get("BTHWANI_BROWSER") == "1":
        h.stage = "measured offer browser"
        result = subprocess.run(
            [os.environ.get("BTHWANI_NODE", "node"), str(ROOT / "tests/journeys/measured-quantity/browser.cjs")],
            input=json.dumps([h.url, [merchant.email, merchant.password], [customer.email, customer.password],
                              store, ui_product["variantId"], "متجر القياس"]),
            text=True, timeout=240, capture_output=True, check=False,
            env={**os.environ, "BTHWANI_WORKTREE": str(Path(os.environ.get("BTHWANI_WORKTREE", ROOT)).resolve())},
        )
        if result.returncode:
            raise RuntimeError(redact_diagnostic(result.stderr[-5000:]))
        browser_receipt = json.loads([line for line in result.stdout.splitlines() if line.startswith("{")][-1])
        browser_item, browser_order = browser_receipt["itemId"], browser_receipt["orderId"]
        h.check("Browser creates one measured offer", h.sql(
            f"SELECT count(*) FROM catalog.store_items WHERE store_id={store} AND id={browser_item}") == "1")
        h.check("Browser order reserves the reviewed physical amount", h.sql(
            f"SELECT quantity FROM inventory.reservations WHERE order_id={browser_order}") == "400")
        runpy.run_path(str(Path(__file__).with_name("return_browser.py")))["verify_return_browser"](
            h, operator, merchant, customer, store, item, "متجر القياس")
    print(f"PASS measured quantity qualification ({h.checks} checks)", flush=True)


def main():
    worktree = Path(os.environ.get("BTHWANI_WORKTREE", ROOT)).resolve()
    with RuntimeHarness(worktree, tmpfs=True) as h:
        actors = [h.register_identity(i) for i in range(1, 5)]
        verify(h, *actors)


if __name__ == "__main__":
    main()
