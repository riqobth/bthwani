import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

from scope import SCOPES, select_scopes


class ProductScopeTests(unittest.TestCase):
    def test_contract_change_selects_both_contract_consumers(self):
        self.assertEqual(
            select_scopes("pull_request", "", ["backend/contracts/http/openapi.json"]),
            {"backend", "frontend", "contracts"},
        )
        for path, expected in (
            ("backend/internal/transport/httpapi/api.gen.go", {"backend", "contracts"}),
            ("packages/api-client/src/generated/api.generated.ts", {"frontend", "contracts"}),
            ("packages/api-client/package.json", {"frontend", "contracts"}),
            ("tools/check-openapi-bindings.py", {"tooling", "contracts"}),
        ):
            with self.subTest(path=path):
                self.assertEqual(select_scopes("pull_request", "", [path]), expected)

    def test_go_dev_tooling_changes_select_backend_job(self):
        for path in ("infra/dev/gateway/main.go", "infra/dev/local-bridge/main.go", "infra/dev/identity/mail-sink.go"):
            with self.subTest(path=path):
                self.assertEqual(
                    select_scopes("pull_request", "", [path]),
                    {"tooling", "backend"},
                )

    def test_explicit_dispatch_and_empty_diff(self):
        self.assertEqual(select_scopes("workflow_dispatch", "typecheck", []), {"typecheck"})
        self.assertEqual(select_scopes("pull_request", "", []), set(SCOPES))

    def test_move_between_owners_selects_both_jobs(self):
        with tempfile.TemporaryDirectory(prefix="bthwani-ci-scope-") as temp:
            root = Path(temp)

            def git(*args):
                return subprocess.check_output(["git", *args], cwd=root, text=True).strip()

            git("init", "-q")
            git("config", "user.name", "Scope Test")
            git("config", "user.email", "scope-test@example.invalid")
            git("config", "diff.renames", "true")
            (root / "backend").mkdir()
            (root / "apps").mkdir()
            (root / "backend" / "moved.txt").write_text("identical contents\n")
            git("add", ".")
            git("commit", "-qm", "base")
            base = git("rev-parse", "HEAD")
            git("mv", "backend/moved.txt", "apps/منقول.txt")
            git("commit", "-qm", "move")

            result = subprocess.check_output(
                [sys.executable, "-B", str(Path(__file__).with_name("scope.py").resolve())],
                cwd=root,
                env={**os.environ, "EVENT_NAME": "pull_request", "PR_BASE": base},
                text=True,
            )
            selected = {line for line in result.splitlines() if line.endswith("=true")}
            self.assertEqual(selected, {"run_backend=true", "run_frontend=true"})

    def test_documentation_and_unknown_inputs(self):
        self.assertEqual(select_scopes("pull_request", "", ["docs/PRODUCT.md"]), set())
        self.assertEqual(select_scopes("pull_request", "", ["new-build-config"]), set(SCOPES))

    def test_database_and_shared_workflow_inputs(self):
        self.assertEqual(select_scopes("pull_request", "", ["backend/database/migrations/00001.sql"]),
                         {"backend", "database"})
        self.assertEqual(select_scopes("pull_request", "", [".github/actions/setup-node-pnpm/action.yml"]),
                         set(SCOPES))

    def test_database_verification_inputs_select_their_consumers(self):
        for path in ("tools/verify-database.py", "tools/locked-migrate/main.go",
                     "tools/generate-sqlc.py", "infra/dev/sql_sources.py"):
            with self.subTest(path=path):
                self.assertTrue({"tooling", "database"} <= select_scopes("pull_request", "", [path]))
        self.assertIn("database", select_scopes("pull_request", "", ["backend/sqlc.yaml"]))
        self.assertIn("database", select_scopes("pull_request", "", ["backend/database/migrations.sha256"]))
        self.assertIn("database", select_scopes("pull_request", "", ["backend/internal/modules/finance/internal/queries/query.sql"]))
        self.assertIn("database", select_scopes("pull_request", "", ["backend/internal/modules/finance/testdata/return_evidence_verify.sql"]))
        self.assertIn("database", select_scopes("pull_request", "", ["infra/dev/build.py"]))
        for path in ("infra/dev/demo/market.sql", "infra/dev/demo/captain-tip.sql",
                     "infra/dev/demo/captain-shift.sql", "infra/dev/demo/ride-rating-appeal.sql",
                     "infra/dev/demo/ride-offers.sql", "infra/dev/demo/new-scenario.sql",
                     "infra/dev/verify-market.py", "infra/dev/synthetic_accounts.py"):
            self.assertIn("database", select_scopes("pull_request", "", [path]))
        self.assertEqual(select_scopes("pull_request", "", ["infra/dev/demo/delivery.sql"]),
                         {"tooling", "database"})

    def test_ci_test_changes_select_tooling(self):
        self.assertEqual(select_scopes("pull_request", "", ["infra/ci/test_scope.py"]), {"tooling"})
        self.assertEqual(select_scopes("pull_request", "", ["infra/ci/scope.py"]), set(SCOPES))
        for path in ("tools/ci-coverage.py", "sonar-project.properties"):
            with self.subTest(path=path):
                self.assertEqual(select_scopes("pull_request", "", [path]), set(SCOPES))

    def test_main_and_merge_queue_run_all_scopes(self):
        for event in ("push", "merge_group"):
            self.assertEqual(select_scopes(event, "", []), set(SCOPES))
