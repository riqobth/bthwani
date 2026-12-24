"""Verify revision-fenced Merchant availability recovery in an isolated runtime."""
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
        merchant, operator = [h.register_identity(i) for i in (1, 2)]
        h.sql(
            "INSERT INTO identity.people(id) VALUES (1),(2);"
            "INSERT INTO identity.identity_links(provider_subject,person_id) VALUES "
            f"('{merchant.subject}',1),('{operator.subject}',2);"
            "INSERT INTO merchants.merchants(id,person_id,state) VALUES (1,1,'active');"
            "INSERT INTO operators.operators(id,person_id,state) VALUES (2,2,'active');"
        )
        store = int(h.sql(f"SELECT merchants.create_draft('{merchant.subject}',gen_random_uuid(),'Recovery Store');"))
        h.sql(
            f"SELECT merchants.save_draft('{merchant.subject}',{store},1,'Recovery Store','Aden','Main Street','Grocery','submitted');"
            f"SELECT merchants.review_submission('{operator.subject}',{store},2,'publish','');"
        )
        item = int(h.sql(f"SELECT catalog.create_item('{merchant.subject}',{store},gen_random_uuid(),'Legacy item','piece',100,'YER',5,true);"))
        # A historical order without a committed handover method exercises the
        # existing walk-in compatibility path without making a payment.
        h.sql(
            f"INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,revision) "
            f"VALUES(nextval('commerce.order_ids'),gen_random_uuid(),1,{store},'ready','YER',100,3);"
        )
        order = int(h.sql(f"SELECT id FROM commerce.orders WHERE store_id={store} ORDER BY id DESC LIMIT 1;"))
        h.sql(
            f"INSERT INTO commerce.order_items(order_id,item_id,catalog_stock_id,stock_id,title,unit,unit_price_minor,quantity,line_total_minor) "
            f"SELECT {order},id,stock_id,stock_id,'Legacy item','piece',100,1,100 FROM catalog.store_items WHERE id={item};"
        )
        path = f"/stores/{store}/availability"

        def current():
            status, value = h.call(path, headers=merchant.headers)
            h.check("Authorized availability read", status == 200)
            return value

        process = subprocess.Popen(
            [os.environ.get("BTHWANI_NODE", "node"), str(ROOT / "tests/journeys/navigation/merchant-availability-recovery.cjs")],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            text=True, bufsize=1, env={**os.environ, "BTHWANI_WORKTREE": str(ROOT)},
        )
        try:
            send_signal(process, json.dumps([h.url, merchant.email, merchant.password, "Recovery Store", store, order]))
            wait_for_signal(process, "CONCURRENT")
            before = current()
            h.check("Retry opened intake", before["acceptingOrders"])
            revision = int(before["revision"])
            result = int(h.sql(f"SELECT merchants.set_store_availability('{merchant.subject}',{store},{revision},false,'تغيير آخر',true,false);"))
            h.check("Concurrent owner change committed", result == revision + 1)
            send_signal(process, "CONCURRENT_DONE")
            wait_for_signal(process, "FENCE")
            fenced = current()
            h.check("Retaining kept the pause", not fenced["acceptingOrders"] and fenced["pauseReason"] == "تغيير آخر")
            h.check("Late original cannot commit", int(h.sql(
                f"SELECT merchants.set_store_availability('{merchant.subject}',{store},{int(fenced['revision'])-1},true,'',true,false);"
            )) == -1)
            send_signal(process, "FENCE_DONE")
            wait_for_signal(process, "REVOKE")
            h.sql(f"UPDATE identity.store_access_grants SET revoked_at=now() WHERE person_id=1 AND store_id={store};")
            h.check("Revoked grant denies read", h.call(path, headers=merchant.headers)[0] == 404)
            send_signal(process, "REVOKE_DONE")
            wait_for_signal(process, "RESTORE")
            h.sql(f"UPDATE identity.store_access_grants SET revoked_at=NULL WHERE person_id=1 AND store_id={store};")
            h.check("Restored grant permits read", h.call(path, headers=merchant.headers)[0] == 200)
            send_signal(process, "RESTORE_DONE")
            wait_for_signal(process, "FINAL")
            h.check("Recovered retry opened intake", current()["acceptingOrders"])
            send_signal(process, "FINAL_DONE")
            stdout, stderr = process.communicate(timeout=30)
            if process.returncode:
                raise RuntimeError(redact_diagnostic(stderr[-3500:]))
            h.check("Merchant browser recovery completed", "PASS availability recovery" in stdout)
            print(stdout.strip(), flush=True)
        finally:
            if process.poll() is None:
                process.kill()
                process.communicate()
        print(f"RESULT {h.checks} checks in {time.monotonic()-started:.2f}s", flush=True)


if __name__ == "__main__":
    main()
