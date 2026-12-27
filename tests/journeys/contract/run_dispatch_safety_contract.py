"""Self-contained HTTP contract journey for vehicle safety holds (00176-00177)
and Merchant specific BTHWANI Captain selection + targeted offer flag (00178-00180).

Runs on RuntimeHarness with disposable PostgreSQL (tmpfs), Kratos, migrations,
and loopback Go API. Zero shared global state.
"""

from __future__ import annotations

import concurrent.futures
import os
import threading
import json
import subprocess
import pathlib
import sys
import uuid

ROOT = pathlib.Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tests/journeys/_shared"))

from harness import RuntimeHarness, redact_diagnostic  # noqa: E402


def main() -> int:
    worktree = pathlib.Path(os.environ.get("BTHWANI_WORKTREE", ROOT)).resolve()
    with RuntimeHarness(worktree, tmpfs=True) as h:
        def browser(role, identity, context="", order_id=0, action=""):
            if os.environ.get("BTHWANI_BROWSER") != "1":
                return
            result = subprocess.run(
                [os.environ.get("BTHWANI_NODE", "node"),
                 str(ROOT / "tests/journeys/contract/dispatch-safety-browser.cjs")],
                input=json.dumps([h.url, role, [identity.email, identity.password], context, order_id, action]),
                text=True, timeout=110, check=False, capture_output=True,
            )
            if result.returncode:
                raise RuntimeError(redact_diagnostic(result.stderr[-2000:]))
            h.check(f"{role} browser journey", True)
            receipts = [line for line in result.stdout.splitlines() if line.startswith("{")]
            return json.loads(receipts[-1]) if receipts else None

        h.stage = "register"
        op = h.register_identity(1)
        owner = h.register_identity(2)
        cust = h.register_identity(3)
        cap_a = h.register_identity(4)
        cap_b = h.register_identity(5)
        h.check("five distinct real identities", len({x.subject for x in (op, owner, cust, cap_a, cap_b)}) == 5)

        h.stage = "seed"
        h.sql(
            "INSERT INTO identity.people(id) VALUES (1),(2),(3),(4),(5);"
            "INSERT INTO identity.identity_links(provider_subject, person_id) VALUES "
            f"('{op.subject}',1),('{owner.subject}',2),('{cust.subject}',3),"
            f"('{cap_a.subject}',4),('{cap_b.subject}',5);"
            "INSERT INTO operators.operators(id, person_id, state) VALUES (1, 1, 'active');"
            "INSERT INTO merchants.merchants(id, person_id, state) VALUES (2, 2, 'active');"
            "INSERT INTO fulfillment.captains(person_id, active, available_until) VALUES "
            "(4, true, clock_timestamp() + interval '1 hour'),"
            "(5, true, clock_timestamp() + interval '1 hour');"
        )

        # Create geography, published store, item, funded customer wallet, and ready delivery order
        store_id = int(h.sql(
            f"SELECT merchants.create_draft('{owner.subject}'::uuid, '{uuid.uuid4()}'::uuid, 'Dispatch Store');"
        ))
        city_id = int(h.sql(f"SELECT geography.create_city('{op.subject}'::uuid, 'YE', 'Aden');"))
        area_id = int(h.sql(f"SELECT geography.create_service_area('{op.subject}'::uuid, {city_id}, 'Crater');"))
        h.sql(
            f"SELECT merchants.save_categorized_draft('{owner.subject}'::uuid, {store_id}, 1, 'Dispatch Store', 'Aden', 'Main St', (SELECT id FROM merchants.discovery_categories WHERE destination='stores' AND name_ar='البقالات والسوبر ماركت'), 'submitted');"
            f"SELECT merchants.review_submission('{op.subject}'::uuid, {store_id}, 2, 'publish', '');"
            f"SELECT merchants.set_store_availability('{owner.subject}'::uuid, {store_id}, 1, true, '', true, true, next_service_area_ids => ARRAY[{area_id}]);"
        )
        item_id = int(h.sql(
            f"SELECT catalog.create_item('{owner.subject}'::uuid, {store_id}, '{uuid.uuid4()}'::uuid, 'Tea', 'Box', 500, 'YER', 10, true);"
        ))
        h.sql(
            "DO $$ DECLARE acc bigint; clr bigint; e bigint; BEGIN "
            "acc := finance.ensure_account('customer', 3, 'available', 'YER'); "
            "clr := finance.ensure_account('platform', 0, 'clearing', 'YER'); "
            "e := finance.next_entry('ds_topup', 'topup', 3, 'YER', 5000); "
            "INSERT INTO finance.postings(entry_id, account_id, amount_minor) VALUES (e, clr, -5000), (e, acc, 5000); "
            "UPDATE finance.accounts SET balance_minor = balance_minor - 5000 WHERE id = clr; "
            "UPDATE finance.accounts SET balance_minor = balance_minor + 5000 WHERE id = acc; "
            "END $$;"
        )
        order_id = int(h.sql(
            f"SELECT commerce.create_order_with_tender('{cust.subject}'::uuid, {store_id}, '{uuid.uuid4()}'::uuid, "
            f"ARRAY[{item_id}], ARRAY[1], 'delivery', {area_id}, 'Street 1', 'Ali', 'bthwani', NULL, NULL, NULL, 'wallet');"
        ))
        h.sql(
            f"SELECT finance.hold_order_payment('{cust.subject}'::uuid, {order_id}, '{uuid.uuid4()}'::uuid);"
            f"UPDATE commerce.orders SET status = 'ready' WHERE id = {order_id};"
        )
        rev = int(h.sql(f"SELECT revision FROM commerce.orders WHERE id = {order_id};"))

        h.check(
            "Automatic reoffer without a delivery is rejected",
            h.call(f"/stores/{store_id}/orders/{order_id}/reoffer-automatic", "POST",
                   {"revision": rev}, headers=owner.headers)[0] == 409,
        )
        h.check(
            "Rejected reoffer preserves order revision and absence of delivery",
            int(h.sql(f"SELECT revision FROM commerce.orders WHERE id={order_id}")) == rev
            and h.sql(f"SELECT count(*) FROM fulfillment.deliveries WHERE order_id={order_id}") == "0",
        )

        h.stage = "vehicles"
        # Register vehicle for Captain B so Operator can place a safety hold
        s, v_b = h.call(
            "/captain/vehicle",
            "PUT",
            {"vehicleType": "motorcycle", "plateNumber": "ADN-77", "makeModel": "Honda", "color": "Red", "revision": 0},
            headers=cap_b.headers,
        )
        h.check("Captain B registers vehicle", s == 200 and v_b["revision"] == 1)

        h.stage = "safety-holds-auth"
        h.check("unauthenticated operator holds denied", h.call("/operator/fleet/vehicle-safety-holds")[0] == 401)
        h.check("customer denied operator holds", h.call("/operator/fleet/vehicle-safety-holds", headers=cust.headers)[0] == 403)
        h.check("merchant denied operator holds", h.call("/operator/fleet/vehicle-safety-holds", headers=owner.headers)[0] == 403)
        h.check("captain A denied operator holds", h.call("/operator/fleet/vehicle-safety-holds", headers=cap_a.headers)[0] == 403)
        h.check("captain B starts with zero holds", h.call("/captain/vehicle/safety-holds", headers=cap_b.headers) == (200, []))

        h.stage = "safety-hold-place"
        place_req = str(uuid.uuid4())
        place_body = {
            "requestId": place_req,
            "vehicleRevision": 1,
            "reason": "Brake issue",
            "returnConditions": "Replace brake pads",
        }
        h.check(
            "non-operator cannot place safety hold",
            h.call("/operator/fleet/vehicles/5/safety-holds", "POST", place_body, headers=owner.headers)[0] == 403,
        )
        if os.environ.get("BTHWANI_BROWSER") == "1":
            placement = browser("operator", op, "place")
            place_body = placement["body"]
            s, hold = 200, placement["receipt"]
        else:
            s, hold = h.call("/operator/fleet/vehicles/5/safety-holds", "POST", place_body, headers=op.headers)
        h.check("operator places safety hold on Captain B", s == 200 and hold["active"] is True and hold["captainPersonId"] == 5)
        hold_id = hold["id"]
        s_rep, hold_rep = h.call("/operator/fleet/vehicles/5/safety-holds", "POST", place_body, headers=op.headers)
        h.check("idempotent safety hold replay returns same record", s_rep == 200 and hold_rep["id"] == hold_id)
        s_cap, cap_holds = h.call("/captain/vehicle/safety-holds", headers=cap_b.headers)
        h.check("Captain B sees active safety hold", s_cap == 200 and len(cap_holds) == 1 and cap_holds[0]["id"] == hold_id)
        s_op, op_holds = h.call("/operator/fleet/vehicle-safety-holds?captainPersonId=5", headers=op.headers)
        h.check("Operator filters safety holds by captainPersonId", s_op == 200 and len(op_holds) == 1 and op_holds[0]["id"] == hold_id)

        browser("captain", cap_b, "held")

        h.stage = "merchant-candidates"
        h.check("customer denied candidate list", h.call(f"/stores/{store_id}/bthwani-candidates", headers=cust.headers)[0] == 403)
        s, cands = h.call(f"/stores/{store_id}/bthwani-candidates", headers=owner.headers)
        h.check(
            "Merchant sees only eligible Captain A (excludes safety-held Captain B) without plateNumber",
            s == 200 and len(cands) == 1 and cands[0]["captainPersonId"] == 4 and "plateNumber" not in cands[0],
        )
        h.check(
            "Merchant cannot target safety-held Captain B",
            h.call(
                f"/stores/{store_id}/orders/{order_id}/offer-captain",
                "POST",
                {"revision": rev, "captainPersonId": 5},
                headers=owner.headers,
            )[0] == 409,
        )

        h.stage = "targeted-offer"
        if os.environ.get("BTHWANI_BROWSER") == "1":
            receipt = browser("merchant", owner, "Dispatch Store", order_id)
            s = 200
        else:
            barrier = threading.Barrier(2)
            def target():
                barrier.wait(timeout=5)
                return h.call(
                    f"/stores/{store_id}/orders/{order_id}/offer-captain",
                    "POST", {"revision": rev, "captainPersonId": 4}, headers=owner.headers,
                )
            with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
                first, second = [pool.submit(target) for _ in range(2)]
                (s, receipt), replay = first.result(), second.result()
            h.check("Concurrent identical targeted offers return one receipt", s == 200 and replay == (s, receipt))
        h.check("Merchant targets Captain A", s == 200 and receipt["revision"] == rev + 1)
        rev = receipt["revision"]
        s_replay, receipt_replay = h.call(
            f"/stores/{store_id}/orders/{order_id}/offer-captain",
            "POST",
            {"revision": rev - 1, "captainPersonId": 4},
            headers=owner.headers,
        )
        h.check("targeted offer replay returns same revision", s_replay == 200 and receipt_replay["revision"] == rev)
        h.check(
            "Changed Captain cannot replay the original targeted offer",
            h.call(f"/stores/{store_id}/orders/{order_id}/offer-captain", "POST",
                   {"revision": rev - 1, "captainPersonId": 5}, headers=owner.headers)[0] == 409,
        )

        s_a, tasks_a = h.call("/orders/deliveries", headers=cap_a.headers)
        s_b, tasks_b = h.call("/orders/deliveries", headers=cap_b.headers)
        h.check(
            "Captain A sees targeted offer with targeted=true",
            s_a == 200 and len(tasks_a) == 1 and tasks_a[0]["orderId"] == order_id and tasks_a[0].get("targeted") is True,
        )
        h.check("Safety-held Captain B does not see targeted offer", s_b == 200 and tasks_b == [])
        h.check(
            "no Store affiliation membership created by targeting",
            h.sql(f"SELECT count(*) FROM fulfillment.memberships WHERE person_id = 4 AND store_id = {store_id};") == "0",
        )

        h.stage = "captain-decline-and-release"
        if os.environ.get("BTHWANI_BROWSER") == "1":
            dec_res = browser("captain", cap_a)
            s_dec = 200
        else:
            s_dec, dec_res = h.call(
                f"/orders/{order_id}/delivery", "POST",
                {"action": "decline", "revision": str(rev)}, headers=cap_a.headers,
            )
        h.check("Captain A declines targeted offer", s_dec == 200 and dec_res["revision"] == str(rev + 1))
        rev = int(dec_res["revision"])

        store_status, store_orders = h.call(f"/stores/{store_id}/orders", headers=owner.headers)
        h.check("Merchant sees withdrawn offer after decline",
                store_status == 200 and any(o["id"] == order_id and o.get("deliveryStatus") == "withdrawn"
                                            for o in store_orders))

        # Release Captain B's safety hold
        if os.environ.get("BTHWANI_BROWSER") == "1":
            release = browser("operator", op, "release")
            rel_body = release["body"]
            s_rel, released = 200, release["receipt"]
        else:
            rel_body = {"requestId": str(uuid.uuid4()), "vehicleRevision": 1, "releaseNote": "Brakes replaced"}
            s_rel, released = h.call(
                f"/operator/fleet/vehicle-safety-holds/{hold_id}/release", "POST", rel_body, headers=op.headers,
            )
        h.check(
            "release replay returns the same decision",
            h.call(f"/operator/fleet/vehicle-safety-holds/{hold_id}/release", "POST", rel_body, headers=op.headers)
            == (200, released),
        )
        h.check("Operator releases safety hold", s_rel == 200 and released["active"] is False)

        # Return order to automatic distribution
        if os.environ.get("BTHWANI_BROWSER") == "1":
            auto_res = browser("merchant", owner, "Dispatch Store", order_id, "automatic")
            s_auto = 200
        else:
            s_auto, auto_res = h.call(
                f"/stores/{store_id}/orders/{order_id}/reoffer-automatic",
                "POST", {"revision": rev}, headers=owner.headers,
            )
        h.check("Merchant returns order to automatic distribution", s_auto == 200 and auto_res["revision"] == rev + 1)
        rev = auto_res["revision"]

        s_a, tasks_a = h.call("/orders/deliveries", headers=cap_a.headers)
        s_b, tasks_b = h.call("/orders/deliveries", headers=cap_b.headers)
        h.check(
            "automatic offer omits targeted flag for both Captain A and released Captain B",
            s_a == 200 and s_b == 200
            and len(tasks_a) == 1 and "targeted" not in tasks_a[0]
            and len(tasks_b) == 1 and "targeted" not in tasks_b[0],
        )
        # CRITICAL regression check from PR #95 runtime-core failure:
        h.check(
            "unassigned Captain B cannot decline an automatic offer",
            h.call(
                f"/orders/{order_id}/delivery",
                "POST",
                {"action": "decline", "revision": str(rev)},
                headers=cap_b.headers,
            )[0] == 404,
        )
        s_claim, claim_res = h.call(
            f"/orders/{order_id}/delivery",
            "POST",
            {"action": "claim", "revision": str(rev)},
            headers=cap_b.headers,
        )
        h.check("released Captain B can claim automatic offer", s_claim == 200 and claim_res["revision"] == str(rev + 1))

        print(f"RESULT {h.checks} checks passed", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
