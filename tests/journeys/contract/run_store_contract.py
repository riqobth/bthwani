"""Self-contained Store access & contract journey running on RuntimeHarness.

Zero shared global state, zero dependency on verify_dev.py ordering.
"""

from __future__ import annotations

import os
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tests/journeys/_shared"))
sys.path.insert(0, str(ROOT / "tests/journeys/merchant-store-access/qualification"))

from harness import RuntimeHarness  # noqa: E402
from postman_evidence import run_collection  # noqa: E402


def main() -> int:
    worktree = pathlib.Path(os.environ.get("BTHWANI_WORKTREE", ROOT)).resolve()
    postman_env = os.environ.get("BTHWANI_POSTMAN")
    with RuntimeHarness(worktree, tmpfs=True) as h:
        h.stage = "register"
        a = h.register_identity(1)
        b = h.register_identity(2)
        c = h.register_identity(3)
        h.check("three distinct real identities", len({a.subject, b.subject, c.subject}) == 3)

        h.stage = "seed"
        h.sql(
            "INSERT INTO identity.people VALUES (1),(2);"
            "INSERT INTO merchants.stores VALUES(10,'Store A'),(20,'Store B');"
            "INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(1,10),(2,20);"
            f"INSERT INTO identity.identity_links VALUES ('{a.subject}',1),('{b.subject}',2);"
            "INSERT INTO merchants.merchants VALUES (101,1,'active'),(102,2,'active');"
            "INSERT INTO merchants.store_owners VALUES (10,101),(20,102);"
        )
        h.check(
            "runtime cannot assign ownership or admit Merchants",
            h.sql(
                "SELECT NOT has_table_privilege('scope_runtime','merchants.merchants','INSERT,UPDATE,DELETE') "
                "AND NOT has_table_privilege('scope_runtime','merchants.store_owners','INSERT,UPDATE,DELETE')"
            ) == "t",
        )

        h.stage = "access tests"
        h.check("unauthenticated list denied", h.call("/stores")[0] == 401)
        h.check("unmapped identity denied", h.call("/stores", headers=c.headers)[0] == 403)
        h.check("A list only own store", h.call("/stores", headers=a.headers) == (200, [{"id": 10, "name": "Store A"}]))
        h.check("B list only own store", h.call("/stores", headers=b.headers) == (200, [{"id": 20, "name": "Store B"}]))
        h.check("spoof actor ignored", h.call("/stores", headers={**a.headers, "X-Probe-Actor": "2"}) == (200, [{"id": 10, "name": "Store A"}]))
        h.check("A own detail", h.call("/stores/10", headers=a.headers) == (200, {"id": 10, "name": "Store A"}))
        h.check("A cross-store denied", h.call("/stores/20", headers=a.headers)[0] == 404)
        h.check("B cross-store denied", h.call("/stores/10", headers=b.headers)[0] == 404)
        h.check("unknown store same status", h.call("/stores/999", headers=a.headers)[0] == 404)
        h.check("malformed store id denied", h.call("/stores/abc", headers=a.headers)[0] == 400)

        h.stage = "privileges"
        h.check(
            "runtime cannot write mapping or grants",
            h.sql(
                "SELECT NOT has_table_privilege('scope_runtime','identity.identity_links','INSERT,UPDATE,DELETE') "
                "AND NOT has_table_privilege('scope_runtime','identity.store_access_grants','INSERT,UPDATE,DELETE')"
            ) == "t",
        )

        if postman_env:
            h.stage = "Postman Store contract"
            run_collection(
                pathlib.Path(postman_env).resolve(),
                worktree / "postman/collections/merchant-store-contract",
                worktree / "backend/contracts/http/openapi.json",
                {"baseUrl": h.url, "tokenA": a.token, "tokenB": b.token, "tokenUnmapped": c.token},
                h.check,
            )
        else:
            print("NOT RUN optional Postman contract checks (BTHWANI_POSTMAN unset)", flush=True)

        print(f"RESULT {h.checks} checks passed", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
