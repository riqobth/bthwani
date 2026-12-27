"""Verify Customer Store availability refresh and recovery in an isolated runtime."""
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
        h.stage = "customer Store fixture"
        h.sql(
            "INSERT INTO identity.people(id) VALUES (1),(2),(3);"
            "INSERT INTO identity.identity_links(provider_subject,person_id) VALUES "
            f"('{merchant.subject}',1),('{operator.subject}',2),('{customer.subject}',3);"
            "INSERT INTO merchants.merchants(id,person_id,state) VALUES (1,1,'active');"
            "INSERT INTO operators.operators(id,person_id,state) VALUES (2,2,'active');"
        )
        store = int(h.sql(f"SELECT merchants.create_draft('{merchant.subject}',gen_random_uuid(),'Customer Store');"))
        h.sql(
            f"SELECT merchants.save_categorized_draft('{merchant.subject}',{store},1,'Customer Store','Aden','Main Street',(SELECT id FROM merchants.discovery_categories WHERE destination='stores' AND name_ar='البقالات والسوبر ماركت'),'submitted');"
            f"SELECT merchants.review_submission('{operator.subject}',{store},2,'publish','');"
        )
        offer = int(h.sql(f"SELECT catalog.create_item('{merchant.subject}',{store},gen_random_uuid(),'Free offer','piece',0,'YER',5,true);"))
        path = f"/stores/{store}/availability"

        def availability(accepting):
            status, current = h.call(path, headers=merchant.headers)
            h.check("Authorized availability read", status == 200)
            revision = int(current["revision"])
            flag, reason = ("true", "") if accepting else ("false", "إيقاف تجريبي")
            result = int(h.sql(
                f"SELECT merchants.set_store_availability('{merchant.subject}',{store},{revision},{flag},'{reason}',true,false);"
            ))
            h.check("Owner updates availability", result == revision + 1)
            status, saved = h.call(f"/public/stores/{store}")
            h.check("Public availability is durable", status == 200 and saved["acceptingOrders"] == accepting)

        process = subprocess.Popen(
            [os.environ.get("BTHWANI_NODE", "node"), str(ROOT / "tests/journeys/catalogue/customer-store-lifecycle.cjs")],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            text=True, bufsize=1, env={**os.environ, "BTHWANI_WORKTREE": str(ROOT)},
        )
        try:
            send_signal(process, json.dumps([h.url, customer.email, customer.password, store, offer]))
            for signal, accepting in (("PAUSE", False), ("REOPEN", True)):
                wait_for_signal(process, signal)
                availability(accepting)
                send_signal(process, signal + "_DONE")
            for signal, enabled in (("CLOSE_HOURS", True), ("OPEN_HOURS", False)):
                wait_for_signal(process, signal)
                status, current = h.call(path, headers=merchant.headers)
                h.check("Authorized schedule read", status == 200)
                revision = int(current["revision"])
                flag = "true" if enabled else "false"
                result = int(h.sql(
                    f"SELECT merchants.set_store_availability('{merchant.subject}',{store},{revision},true,'',true,false,{flag},'[[],[],[],[],[],[],[]]'::jsonb);"
                ))
                h.check("Owner updates schedule", result == revision + 1)
                status, saved = h.call(f"/public/stores/{store}")
                h.check("Public schedule is durable", status == 200 and saved["openNow"] != enabled)
                send_signal(process, signal + "_DONE")
            for signal, accepting in (("PAUSE_AGAIN", False), ("REOPEN_AGAIN", True)):
                wait_for_signal(process, signal)
                availability(accepting)
                send_signal(process, signal + "_DONE")
            for signal, state, expected in (("SUSPEND", "suspended", 404), ("RESTORE", "active", 200)):
                wait_for_signal(process, signal)
                result = int(h.sql(f"SELECT operators.set_merchant_state('{operator.subject}',1,'{state}');"))
                h.check("Operator changes merchant admission", result == 1)
                h.check("Public Store follows admission", h.call(f"/public/stores/{store}")[0] == expected)
                send_signal(process, signal + "_DONE")
            stdout, stderr = process.communicate(timeout=30)
            if process.returncode:
                raise RuntimeError(redact_diagnostic(stderr[-3500:]))
            h.check("Customer browser lifecycle completed", "PASS current customer Store" in stdout)
            print(stdout.strip(), flush=True)
        finally:
            if process.poll() is None:
                process.kill()
                process.communicate()
        print(f"RESULT {h.checks} checks in {time.monotonic()-started:.2f}s", flush=True)


if __name__ == "__main__":
    main()
