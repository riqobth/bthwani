"""Self-contained catalogue, atomic stock reservation, and ledger invariant journey.

Runs on RuntimeHarness with zero shared global state.
"""

from __future__ import annotations

import os
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tests/journeys/_shared"))

from harness import RuntimeHarness  # noqa: E402


def main() -> int:
    worktree = pathlib.Path(os.environ.get("BTHWANI_WORKTREE", ROOT)).resolve()
    with RuntimeHarness(worktree, tmpfs=True) as h:
        h.stage = "seed"
        cust = h.register_identity(1)
        merch = h.register_identity(2)
        op = h.register_identity(3)
        h.sql(
            "INSERT INTO identity.people VALUES (1),(2),(3);"
            f"INSERT INTO identity.identity_links VALUES ('{cust.subject}',1),('{merch.subject}',2),('{op.subject}',3);"
            "INSERT INTO merchants.merchants VALUES (101,2,'active');"
            "INSERT INTO operators.operators VALUES (201,3,'active');"
        )
        st, draft = h.call("/stores", "POST", {"requestId": "c2000000-0000-4000-8000-000000000001", "name": "متجر الطلبات"}, merch.headers)
        h.check("store draft created", st == 200)
        store_id = draft["id"]
        h.check("store submitted", h.call(f"/stores/{store_id}/draft", "PUT", {"name": "متجر الطلبات", "city": "عدن", "address": "شارع 1", "activity": "بقالة", "stage": "submitted", "revision": "1"}, merch.headers)[0] == 200)
        h.check("store published", h.call(f"/operator/store-submissions/{store_id}/decision", "POST", {"decision": "publish", "note": "", "revision": "2"}, op.headers)[0] == 200)

        h.stage = "seed items via DB owner function and fund wallet"
        item_id = int(h.sql(f"SELECT catalog.create_item('{merch.subject}'::uuid,{store_id},'c2000000-0000-4000-8000-000000000002','حليب','قطعة',200,'YER',5,true)"))
        free_id = int(h.sql(f"SELECT catalog.create_item('{merch.subject}'::uuid,{store_id},'c2000000-0000-4000-8000-000000000003','عينة مجانية','قطعة',0,'YER',3,true)"))
        h.check("paid and free items seeded", item_id > 0 and free_id > 0)
        # Owner-provisioned synthetic funding for this isolated contract fixture.
        h.check("customer wallet funded", h.sql(
            "INSERT INTO finance.synthetic_customer_wallet_bindings VALUES ('synthetic-a','c2000000-0000-4000-8000-000000000011',1);"
            f"SELECT finance.reconcile_synthetic_topup('{op.subject}','synthetic-a',"
            "'c2000000-0000-4000-8000-000000000010','c2000000-0000-4000-8000-000000000011',"
            "'confirmed','YER',1000,0,1000)->>'status'"
        ).endswith("confirmed"))

        h.stage = "order reservation, replay, and cancellation"
        order_req = {
            "requestId": "c2000000-0000-4000-8000-000000000020",
            "storeId": store_id,
            "handoverMethod": "pickup",
            "items": [{"itemId": item_id, "quantity": 2, "expected": {"title": "حليب", "unit": "قطعة", "priceMinor": 200, "currency": "YER"}}],
        }
        st, order = h.call("/orders", "POST", order_req, cust.headers)
        h.check("pickup order created", st == 200 and order["totalMinor"] == 400)
        order_id = order["id"]
        h.check("order replay is idempotent", h.call("/orders", "POST", order_req, cust.headers) == (200, order))
        h.check("stock reserved accurately", h.call(f"/stores/{store_id}/items/{item_id}/stock", headers=merch.headers)[1]["availableQty"] == 3)
        h.check("oversell rejected", h.call("/orders", "POST", {**order_req, "requestId": "c2000000-0000-4000-8000-000000000021", "items": [{**order_req["items"][0], "quantity": 4}]}, cust.headers)[0] == 409)

        st, cancelled = h.call(f"/orders/{order_id}/cancel", "POST", {"revision": order["revision"]}, cust.headers)
        h.check("cancel restores stock once", st == 200 and cancelled["status"] == "cancelled" and h.call(f"/stores/{store_id}/items/{item_id}/stock", headers=merch.headers)[1]["availableQty"] == 5)
        h.check("cancel replay is idempotent", h.call(f"/orders/{order_id}/cancel", "POST", {"revision": order["revision"]}, cust.headers) == (200, cancelled))

        h.stage = "free order creates no ledger postings"
        before_entries = h.sql("SELECT count(*) FROM finance.journal_entries")
        free_req = {
            "requestId": "c2000000-0000-4000-8000-000000000030",
            "storeId": store_id,
            "handoverMethod": "pickup",
            "items": [{"itemId": free_id, "quantity": 1, "expected": {"title": "عينة مجانية", "unit": "قطعة", "priceMinor": 0, "currency": "YER"}}],
        }
        st, free_order = h.call("/orders", "POST", free_req, cust.headers)
        h.check("free order requires no payment", st == 200 and free_order["paymentStatus"] == "not_required")
        h.check("free order writes zero journal entries", h.sql("SELECT count(*) FROM finance.journal_entries") == before_entries)

        h.stage = "global ledger and stock invariants"
        h.check("no zero-valued postings", h.sql("SELECT count(*) FROM finance.postings WHERE amount_minor=0") == "0")
        h.check("balanced journal and accounts", h.sql("SELECT count(*) FROM (SELECT entry_id FROM finance.postings GROUP BY entry_id HAVING SUM(amount_minor) <> 0) t") == "0" and h.sql("SELECT count(*) FROM finance.accounts a LEFT JOIN (SELECT account_id, COALESCE(SUM(amount_minor),0) AS total FROM finance.postings GROUP BY account_id) p ON p.account_id=a.id WHERE a.balance_minor <> COALESCE(p.total,0)") == "0")
        h.check("stock authority matches movement history", h.sql("WITH seq AS (SELECT *,lag(available_after) OVER(PARTITION BY stock_id ORDER BY id) AS prior_qty,lag(unit) OVER(PARTITION BY stock_id ORDER BY id) AS prior_unit FROM inventory.movements), latest AS (SELECT DISTINCT ON(stock_id) stock_id,unit,available_after FROM inventory.movements ORDER BY stock_id,id DESC) SELECT NOT EXISTS(SELECT FROM seq WHERE available_before IS DISTINCT FROM prior_qty OR previous_unit IS DISTINCT FROM prior_unit) AND NOT EXISTS(SELECT FROM inventory.stock s LEFT JOIN latest l ON l.stock_id=s.id WHERE l.stock_id IS NULL OR l.unit<>s.unit OR l.available_after<>s.available_qty)") == "t")

        print(f"RESULT {h.checks} checks passed", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
