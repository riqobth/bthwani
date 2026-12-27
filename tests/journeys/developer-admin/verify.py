"""Qualify developer credential recovery with an isolated Operator and database."""
import json
import os
import pathlib
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tests/journeys/_shared"))
from harness import RuntimeHarness, redact_diagnostic  # noqa: E402


def main():
    with RuntimeHarness(ROOT, tmpfs=True) as h:
        operator = h.register_identity(1)
        h.sql(
            "INSERT INTO identity.people(id) VALUES (997001);"
            f"INSERT INTO identity.identity_links(provider_subject,person_id) VALUES ('{operator.subject}',997001);"
            "INSERT INTO operators.operators(id,person_id,state) VALUES (997001,997001,'active');"
            "INSERT INTO developer.grants(person_id,capability) VALUES "
            "(997001,'credentials_manage'),(997001,'diagnostics_read');"
            "INSERT INTO developer.scope_grants(person_id,capability,owner_scope) VALUES "
            "(997001,'credentials_manage','tenant-a'),(997001,'diagnostics_read','tenant-a');"
        )
        h.stage = "developer administration browser"
        result = subprocess.run(
            [os.environ.get("BTHWANI_NODE", "node"), str(ROOT / "tests/journeys/developer-admin/browser.cjs")],
            input=json.dumps([h.url, [operator.email, operator.password]]),
            text=True, capture_output=True, timeout=120,
            env={**os.environ, "BTHWANI_WORKTREE": str(ROOT)},
        )
        if result.returncode:
            raise RuntimeError(redact_diagnostic(result.stderr[-3500:]))
        print(result.stdout.strip(), flush=True)
        h.check("Credential persisted once and was revoked",
                h.sql("SELECT count(*) FROM developer.api_credentials "
                      "WHERE owner_scope='tenant-a' AND state='revoked'") == "1")


if __name__ == "__main__":
    main()
