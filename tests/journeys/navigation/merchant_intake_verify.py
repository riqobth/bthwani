"""Verify Merchant intake readback, recovery and revalidation in an isolated runtime."""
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
        h.stage = "intake fixture"
        h.sql(
            "INSERT INTO identity.people(id) VALUES (1),(2);"
            "INSERT INTO identity.identity_links(provider_subject,person_id) VALUES "
            f"('{merchant.subject}',1),('{operator.subject}',2);"
            "INSERT INTO merchants.merchants(id,person_id,state) VALUES (1,1,'active');"
            "INSERT INTO operators.operators(id,person_id,state) VALUES (2,2,'active');"
        )
        store = int(h.sql(f"SELECT merchants.create_draft('{merchant.subject}',gen_random_uuid(),'Intake Store');"))
        h.sql(
            f"SELECT merchants.save_draft('{merchant.subject}',{store},1,'Intake Store','Aden','Main Street','Grocery','submitted');"
            f"SELECT merchants.review_submission('{operator.subject}',{store},2,'publish','');"
        )
        h.sql(f"SELECT catalog.create_item('{merchant.subject}',{store},gen_random_uuid(),'Hidden','piece',100,'YER',2,false);")
        path = f"/stores/{store}/availability"

        def pause(reason):
            status, current = h.call(path, headers=merchant.headers)
            h.check("Authorized intake read", status == 200)
            revision = int(current["revision"])
            result = int(h.sql(
                f"SELECT merchants.set_store_availability('{merchant.subject}',{store},{revision},false,'{reason}',true,false);"
            ))
            h.check("Owner pauses intake", result == revision + 1)
            status, saved = h.call(path, headers=merchant.headers)
            h.check("Paused intake is durable", status == 200 and not saved["acceptingOrders"] and saved["pauseReason"] == reason)

        h.stage = "intake browser"
        process = subprocess.Popen(
            [os.environ.get("BTHWANI_NODE", "node"), str(ROOT / "tests/journeys/navigation/merchant-intake-lifecycle.cjs")],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            text=True, bufsize=1, env={**os.environ, "BTHWANI_WORKTREE": str(ROOT)},
        )
        try:
            send_signal(process, json.dumps([h.url, merchant.email, merchant.password, "Intake Store", store]))
            wait_for_signal(process, "ADD_OFFER")
            offer = int(h.sql(f"SELECT catalog.create_item('{merchant.subject}',{store},gen_random_uuid(),'Enabled','piece',100,'YER',2,true);"))
            h.check("Owner enables a new offer", offer > 0)
            send_signal(process, str(offer))
            wait_for_signal(process, "PAUSE")
            pause("إيقاف تجريبي")
            send_signal(process, "PAUSED")
            wait_for_signal(process, "REVOKE")
            h.sql(f"UPDATE identity.store_access_grants SET revoked_at=now() WHERE person_id=1 AND store_id={store};")
            h.check("Revoked grant denies intake", h.call(path, headers=merchant.headers)[0] == 404)
            send_signal(process, "REVOKED")
            wait_for_signal(process, "RESTORE")
            h.sql(f"UPDATE identity.store_access_grants SET revoked_at=NULL WHERE person_id=1 AND store_id={store};")
            h.check("Restored grant permits intake", h.call(path, headers=merchant.headers)[0] == 200)
            send_signal(process, "RESTORED")
            wait_for_signal(process, "PAUSE_AGAIN")
            pause("إيقاف تجريبي ثانٍ")
            changed = int(h.sql(
                f"SELECT catalog.update_item('{merchant.subject}',{store},{offer},1,'Enabled','piece',100,'YER',2,false);"
            ))
            h.check("Owner disables the offer", changed == 2)
            send_signal(process, "PAUSED_AGAIN")
            stdout, stderr = process.communicate(timeout=50)
            if process.returncode:
                raise RuntimeError(redact_diagnostic(stderr[-3500:]))
            h.check("Browser intake lifecycle completed", "PASS current intake" in stdout)
            print(stdout.strip(), flush=True)
        finally:
            if process.poll() is None:
                process.kill()
                process.communicate()
        print(f"RESULT {h.checks} checks in {time.monotonic()-started:.2f}s", flush=True)


if __name__ == "__main__":
    main()
