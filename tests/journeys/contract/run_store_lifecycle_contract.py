"""Self-contained Store draft, publication, suspension, and grant-revocation journey.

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
        merch = h.register_identity(1)
        other = h.register_identity(2)
        op = h.register_identity(3)
        h.sql(
            "INSERT INTO identity.people VALUES (1),(2),(3);"
            f"INSERT INTO identity.identity_links VALUES ('{merch.subject}',1),('{other.subject}',2),('{op.subject}',3);"
            "INSERT INTO merchants.merchants VALUES (101,1,'active'),(102,2,'active');"
            "INSERT INTO operators.operators VALUES (201,3,'active');"
        )

        h.stage = "draft create and idempotent replay"
        req_id = "c1000000-0000-4000-8000-000000000001"
        st, created = h.call("/stores", "POST", {"requestId": req_id, "name": "متجر مستقل"}, merch.headers)
        h.check("draft created", st == 200 and isinstance(created, dict))
        store_id = created["id"]
        h.check("draft replay returns exact same store", h.call("/stores", "POST", {"requestId": req_id, "name": "متجر مستقل"}, merch.headers) == (200, created))
        h.check("conflicting draft replay returns 409", h.call("/stores", "POST", {"requestId": req_id, "name": "اسم مختلف"}, merch.headers)[0] == 409)
        h.check("other merchant cannot read draft", h.call(f"/stores/{store_id}", headers=other.headers)[0] == 404)

        h.stage = "submit and operator direct-only publish"
        draft_payload = {"name": "متجر مستقل", "city": "عدن", "address": "شارع المعلا", "activity": "بقالة", "stage": "submitted", "revision": "1"}
        st, submitted = h.call(f"/stores/{store_id}/draft", "PUT", draft_payload, merch.headers)
        h.check("draft submitted", st == 200 and isinstance(submitted, dict))
        decision_path = f"/operator/store-submissions/{store_id}/decision"
        decision = {"decision": "publish_direct", "revision": "2", "note": ""}
        h.check("merchant cannot self-publish", h.call(decision_path, "POST", decision, merch.headers)[0] == 403)
        st, _ = h.call(decision_path, "POST", decision, op.headers)
        h.check("operator publishes direct-link store", st == 200)
        h.check("direct-link store readable by direct URL", h.call(f"/public/stores/{store_id}")[0] == 200)
        h.check("direct-link store excluded from marketplace list", all(x["id"] != store_id for x in h.call("/public/stores")[1]))
        h.check("conflicting publish decision denied", h.call(decision_path, "POST", {**decision, "decision": "publish"}, op.headers)[0] == 409)

        h.stage = "suspension and reactivation"
        for state in ("pending", "suspended"):
            h.sql(f"UPDATE merchants.merchants SET state='{state}' WHERE id=101")
            h.check(f"{state} blocks creation", h.call("/stores", "POST", {"requestId": "c1000000-0000-4000-8000-000000000002", "name": "Blocked"}, merch.headers)[0] == 403)
            h.check(f"{state} hides store from list", h.call("/stores", headers=merch.headers) == (200, []))
            h.check(f"{state} blocks store detail", h.call(f"/stores/{store_id}", headers=merch.headers)[0] == 404)
        h.sql("UPDATE merchants.merchants SET state='active' WHERE id=101")
        h.check("reactivation restores store access", h.call(f"/stores/{store_id}", headers=merch.headers)[0] == 200)

        h.stage = "grant revocation"
        h.sql("UPDATE identity.store_access_grants SET revoked_at=now() WHERE person_id=1")
        h.check("revoked grant denies list immediately", h.call("/stores", headers=merch.headers) == (200, []))
        h.check("revoked grant denies detail immediately", h.call(f"/stores/{store_id}", headers=merch.headers)[0] == 404)
        h.check("replay cannot restore revoked access", h.call("/stores", "POST", {"requestId": req_id, "name": "متجر مستقل"}, merch.headers)[0] == 409)

        print(f"RESULT {h.checks} checks passed", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
