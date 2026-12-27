import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

from ci_scope import SCOPES, select_scopes


class ProductScopeTests(unittest.TestCase):
    def test_contract_change_selects_both_contract_consumers(self):
        self.assertEqual(
            select_scopes("pull_request", "", ["backend/contracts/http/openapi.json"]),
            {"backend", "frontend"},
        )

    def test_gateway_change_selects_its_build_job(self):
        self.assertEqual(
            select_scopes("pull_request", "", ["infra/dev/gateway/main.go"]),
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
                [sys.executable, "-B", str(Path(__file__).with_name("ci_scope.py").resolve())],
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

    def test_main_and_merge_queue_run_all_scopes(self):
        for event in ("push", "merge_group"):
            self.assertEqual(select_scopes(event, "", []), set(SCOPES))
