"""Verify the live Merchant performance readback using an isolated runtime."""
import json
import os
import pathlib
import select
import subprocess
import sys
import time

ROOT = pathlib.Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tests/journeys/_shared"))
from harness import RuntimeHarness, redact_diagnostic  # noqa: E402


def wait_for_signal(process, expected, timeout=50):
    readable, _, _ = select.select([process.stdout], [], [], timeout)
    if not readable:
        raise RuntimeError(f"Timed out waiting for {expected}")
    line = process.stdout.readline().strip()
    if line != expected:
        diagnostic = redact_diagnostic(process.stderr.read()[-2000:]) if not line else ""
        raise RuntimeError(f"Unexpected browser signal {line!r} while waiting for {expected}. {diagnostic}")


def send_signal(process, signal):
    process.stdin.write(signal + "\n")
    process.stdin.flush()


def main():
    if os.environ.get("BTHWANI_BROWSER") != "1":
        raise SystemExit("This journey requires BTHWANI_BROWSER=1.")
    started = time.monotonic()
    with RuntimeHarness(ROOT, tmpfs=True) as h:
        merchant, operator, customer = [h.register_identity(i) for i in (1, 2, 3)]
        h.stage = "performance fixture"
        h.sql(
            "INSERT INTO identity.people(id) VALUES (1),(2),(3);"
            "INSERT INTO identity.identity_links(provider_subject,person_id) VALUES "
            f"('{merchant.subject}',1),('{operator.subject}',2),('{customer.subject}',3);"
            "INSERT INTO merchants.merchants(id,person_id,state) VALUES (1,1,'active');"
            "INSERT INTO operators.operators(id,person_id,state) VALUES (2,2,'active');"
        )
        store = int(h.sql(f"SELECT merchants.create_draft('{merchant.subject}',gen_random_uuid(),'Performance Store');"))
        h.sql(
            f"SELECT merchants.save_draft('{merchant.subject}',{store},1,'Performance Store','Aden','Main Street','Grocery','submitted');"
            f"SELECT merchants.review_submission('{operator.subject}',{store},2,'publish','');"
        )
        path = f"/stores/{store}/performance?days=7"
        status, initial = h.call(path, headers=merchant.headers)
        h.check("Initial scoped performance is empty", status == 200 and initial["counts"]["completed"] == 0)
        h.stage = "performance lifecycle browser"
        process = subprocess.Popen(
            [os.environ.get("BTHWANI_NODE", "node"), str(ROOT / "tests/journeys/navigation/merchant-performance-lifecycle.cjs")],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            text=True, bufsize=1, env={**os.environ, "BTHWANI_WORKTREE": str(ROOT)},
        )
        try:
            send_signal(process, json.dumps([h.url, merchant.email, merchant.password, "Performance Store", store]))
            wait_for_signal(process, "READY")
            h.sql(
                "INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor) "
                f"VALUES (9000001,gen_random_uuid(),3,{store},'completed','YER',250);"
            )
            status, changed = h.call(path, headers=merchant.headers)
            h.check("Owner readback includes the new order", status == 200 and changed["counts"]["completed"] == 1)
            send_signal(process, "CHANGED")
            wait_for_signal(process, "REVOKE")
            h.sql(f"UPDATE identity.store_access_grants SET revoked_at=now() WHERE person_id=1 AND store_id={store};")
            h.check("Revoked grant denies performance", h.call(path, headers=merchant.headers)[0] == 404)
            send_signal(process, "REVOKED")
            wait_for_signal(process, "RESTORE")
            h.sql(f"UPDATE identity.store_access_grants SET revoked_at=NULL WHERE person_id=1 AND store_id={store};")
            send_signal(process, "RESTORED")
            stdout, stderr = process.communicate(timeout=25)
            if process.returncode:
                raise RuntimeError(redact_diagnostic(stderr[-3500:]))
            h.check("Browser lifecycle completed", "PASS automatic refresh" in stdout)
            print(stdout.strip(), flush=True)
        finally:
            if process.poll() is None:
                process.kill()
                process.communicate()
        print(f"RESULT {h.checks} checks in {time.monotonic()-started:.2f}s", flush=True)


if __name__ == "__main__":
    main()
