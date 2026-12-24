"""Verify stock-review readback and catalogue handoff with an isolated Merchant."""
import json
import os
import pathlib
import subprocess
import sys
import time

ROOT = pathlib.Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tests/journeys/_shared"))
from browser_process import send_signal, wait_for_signal  # noqa: E402
from harness import RuntimeHarness, redact_diagnostic  # noqa: E402


def main():
    if os.environ.get("BTHWANI_BROWSER") != "1":
        raise SystemExit("This journey requires BTHWANI_BROWSER=1.")
    started = time.monotonic()
    with RuntimeHarness(ROOT, tmpfs=True) as h:
        merchant, operator, customer = [h.register_identity(i) for i in (1, 2, 3)]
        h.stage = "stock review fixture"
        h.sql(
            "INSERT INTO identity.people(id) VALUES (1),(2),(3);"
            "INSERT INTO identity.identity_links(provider_subject,person_id) VALUES "
            f"('{merchant.subject}',1),('{operator.subject}',2),('{customer.subject}',3);"
            "INSERT INTO merchants.merchants(id,person_id,state) VALUES (1,1,'active');"
            "INSERT INTO operators.operators(id,person_id,state) VALUES (2,2,'active');"
        )
        store = int(h.sql(f"SELECT merchants.create_draft('{merchant.subject}',gen_random_uuid(),'Stock Store');"))
        h.sql(
            f"SELECT merchants.save_draft('{merchant.subject}',{store},1,'Stock Store','Aden','Main Street','Grocery','submitted');"
            f"SELECT merchants.review_submission('{operator.subject}',{store},2,'publish','');"
        )

        def create_item(name):
            return int(h.sql(
                f"SELECT catalog.create_item('{merchant.subject}',{store},gen_random_uuid(),'{name}','piece',100,'YER',2,true);"
            ))

        first = create_item("Stock A")
        h.sql(
            "INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor) "
            f"VALUES (9000001,gen_random_uuid(),3,{store},'completed','YER',100);"
            "INSERT INTO commerce.order_items(order_id,item_id,catalog_stock_id,stock_id,title,unit,unit_price_minor,quantity,line_total_minor) "
            "SELECT 9000001,i.id,s.catalog_stock_id,i.stock_id,'Stock A','piece',100,1,100 "
            f"FROM catalog.store_items i JOIN inventory.stock s ON s.id=i.stock_id WHERE i.id={first};"
        )
        h.stage = "stock review browser"
        process = subprocess.Popen(
            [os.environ.get("BTHWANI_NODE", "node"), str(ROOT / "tests/journeys/navigation/merchant-stock-review.cjs")],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            text=True, bufsize=1, env={**os.environ, "BTHWANI_WORKTREE": str(ROOT)},
        )
        try:
            send_signal(process, json.dumps([h.url, merchant.email, merchant.password, "Stock Store", store, first]))
            wait_for_signal(process, "READY")
            second = create_item("Stock B")
            h.check("Owner catalogue contains the second low-stock offer", second > first)
            send_signal(process, "CHANGED")
            wait_for_signal(process, "HANDOFF")
            third = create_item("Stock C")
            h.check("Owner catalogue contains a newer offer before handoff", third > second)
            send_signal(process, str(third))
            wait_for_signal(process, "REVOKE")
            h.sql(f"UPDATE identity.store_access_grants SET revoked_at=now() WHERE person_id=1 AND store_id={store};")
            h.check("Revoked grant denies catalogue", h.call(f"/stores/{store}/items", headers=merchant.headers)[0] == 404)
            send_signal(process, "REVOKED")
            wait_for_signal(process, "RESTORE")
            h.sql(f"UPDATE identity.store_access_grants SET revoked_at=NULL WHERE person_id=1 AND store_id={store};")
            h.check("Restored grant permits catalogue", h.call(f"/stores/{store}/items", headers=merchant.headers)[0] == 200)
            send_signal(process, "RESTORED")
            stdout, stderr = process.communicate(timeout=25)
            if process.returncode:
                raise RuntimeError(redact_diagnostic(stderr[-3500:]))
            h.check("Browser stock review completed", "PASS stock review" in stdout)
            print(stdout.strip(), flush=True)
        finally:
            if process.poll() is None:
                process.kill()
                process.communicate()
        print(f"RESULT {h.checks} checks in {time.monotonic()-started:.2f}s", flush=True)


if __name__ == "__main__":
    main()
