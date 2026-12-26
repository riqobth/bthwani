"""Populate only the local synthetic storefront-ui profile with original demo media."""
import base64
import argparse
import json
import pathlib
import urllib.error
import urllib.request
import uuid

HERE = pathlib.Path(__file__).resolve().parent
STATE = None
API = "http://127.0.0.1:60282"
IDENTITY = "http://127.0.0.1:60281"


def request(base, path, method="GET", body=None, token=None):
    headers = {"Content-Type": "application/json"}
    if token:
        headers["X-Session-Token"] = token
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(base + path, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=30) as response:
            raw = response.read()
            return json.loads(raw) if raw else None
    except urllib.error.HTTPError as error:
        raise RuntimeError(f"{method} {path}: HTTP {error.code}") from None


def login(role):
    email, password = (STATE / (role + ".txt")).read_text().splitlines()
    flow = request(IDENTITY, "/self-service/login/api")
    result = request(IDENTITY, "/self-service/login?flow=" + flow["id"], "POST",
                     {"method": "password", "identifier": email, "password": password})
    return result["session_token"]


def main():
    global STATE
    parser = argparse.ArgumentParser()
    parser.add_argument("--state", type=pathlib.Path, required=True)
    STATE = parser.parse_args().state.resolve()
    if not STATE.name.endswith("-storefront-ui") or not STATE.is_dir():
        raise RuntimeError("Start the storefront-ui synthetic profile first")
    merchant, operator = login("merchant"), login("operator")
    def api(path, method="GET", body=None, token=merchant):
        return request(API, path, method, body, token)
    def key():
        return str(uuid.uuid4())
    def photo(name):
        return base64.b64encode((HERE / "fixtures" / name).read_bytes()).decode()

    name = "متجر النخيل"
    stores = api("/stores")
    store = next((s for s in stores if s["name"] == name), None)
    if store is None:
        store = api("/stores", "POST", {"name": name, "requestId": key()})
    sid = store["id"]
    draft = api(f"/stores/{sid}/draft")
    if draft["stage"] != "published":
        categories = api("/discovery-categories", token=operator)
        category = next(c["id"] for c in categories if c["nameAr"] == "البقالات والسوبر ماركت")
        api(f"/stores/{sid}/draft", "PUT", {
            "name": name, "revision": draft["revision"], "city": "عدن",
            "address": "شارع النخيل", "categoryId": category, "stage": "submitted"})
        submissions = api("/operator/store-submissions", token=operator)
        sub = next(s for s in submissions if s["id"] == sid)
        api(f"/operator/store-submissions/{sid}/decision", "POST",
            {"revision": sub["revision"], "decision": "publish", "note": ""}, operator)

    consent = api(f"/stores/{sid}/marketplace-consent")
    if consent["allowed"] is not True:
        api(f"/stores/{sid}/marketplace-consent", "PUT", {
            "allowed": True, "revision": consent["revision"]})

    media = api(f"/stores/{sid}/media")
    if not media["publishedRevision"]:
        for kind, filename, alt in (
            ("logo", "store-logo.png", "شعار نخلة متجر النخيل"),
            ("cover", "store-cover.jpg", "واجهة متجر النخيل التجريبي")):
            media = api(f"/stores/{sid}/media", "POST", {
                "revision": media["revision"], "command": "upload", "kind": kind,
                "alt": alt, "rightsReference": "AI generated BTHWANI synthetic demo",
                "rightsConfirmed": True, "base64": photo(filename)})
        media = api(f"/stores/{sid}/media", "POST", {"revision": media["revision"], "command": "submit"})
        media = api(f"/operator/stores/{sid}/media", "POST",
                    {"revision": media["revision"], "command": "publish"}, operator)

    categories = api("/catalogue/categories", token=operator)
    produce = next(c["id"] for c in categories if c["nameAr"] == "الخضروات والفواكه")
    dairy = next(c["id"] for c in categories if c["nameAr"] == "الألبان والبيض")
    items = api(f"/stores/{sid}/items")
    products = [
        ("موز كافنديش", "كجم", 550, "bananas.jpg", produce),
        ("فراولة طازجة", "250 جم", 800, "strawberries.jpg", produce),
        ("حليب طازج كامل الدسم", "2 لتر", 1200, "milk.jpg", dairy),
        ("تفاح أحمر", "كجم", 750, "apples.jpg", produce),
        ("طماطم طازجة", "كجم", 600, "tomatoes.jpg", produce),
        ("خس روماني", "حبة", 450, "lettuce.jpg", produce),
    ]
    for title, unit, price, filename, category in products:
        existing = next((item for item in items if item["title"].startswith(title)), None)
        if existing:
            continue
        proposal = api(f"/stores/{sid}/catalogue-proposals", "POST", {
            "requestId": key(), "scope": "store", "title": title, "brand": "",
            "label": unit, "attributes": {}, "gtin": "", "categoryId": category})
        decision = api(f"/operator/catalogue/proposals/{proposal['id']}/decision", "POST",
                       {"action": "create", "variantId": 0, "note": ""}, operator)
        variant = decision["variant"]["variantId"]
        api(f"/stores/{sid}/catalogue/variants/{variant}/image", "PUT", {
            "expected": "", "base64": photo(filename), "rightsReference": "AI generated BTHWANI synthetic demo",
            "rightsConfirmed": True})
        api(f"/stores/{sid}/shared-catalogue-offers", "POST", {
            "requestId": key(), "variantId": variant, "unit": unit, "priceMinor": price,
            "currency": "YER", "stockQty": 20, "available": True})
    print(f"PASS synthetic storefront {sid}: six products and published media")


if __name__ == "__main__":
    main()
