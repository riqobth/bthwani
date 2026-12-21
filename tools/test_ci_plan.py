import json
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import ci_plan

BASE = "a" * 40


class CiPlanTest(unittest.TestCase):
    def test_push_runs_full_matrix(self):
        result = ci_plan.plan(event="push", has_contract_runner=True)
        for key in (
            "backend",
            "database",
            "frontend",
            "build_backend",
            "build_web",
            "contract_standalone",
            "runtime",
            "postman",
            "browser",
            "schema_check",
        ):
            self.assertTrue(result[key], key)
        shards = json.loads(result["journey_shards"])
        self.assertEqual(len(shards), ci_plan.MAX_JOURNEY_SHARDS)

    def test_standalone_contract_pr_skips_frontend_and_browser(self):
        files = [
            "tests/journeys/_shared/harness.py",
            "tests/journeys/_shared/test_harness.py",
            "tests/journeys/_shared/run_all.py",
            "tests/journeys/contract/run_store_contract.py",
            "tests/journeys/contract/run_auth_browser_contract.py",
            "tests/journeys/contract/run_store_lifecycle_contract.py",
            "tests/journeys/contract/run_catalogue_orders_contract.py",
        ]
        result = ci_plan.plan(event="pull_request", base=BASE, files=files, has_contract_runner=True)
        self.assertTrue(result["build_backend"])
        self.assertTrue(result["contract_standalone"])
        self.assertTrue(result["schema_check"])
        for skipped in ("backend", "database", "frontend", "build_web", "runtime", "postman", "browser"):
            self.assertFalse(result[skipped], skipped)

    def test_tool_test_only_runs_backend_only(self):
        result = ci_plan.plan(
            event="pull_request",
            base=BASE,
            files=["tools/ci_plan.py", "tools/test_ci_plan.py"],
            has_contract_runner=True,
        )
        self.assertTrue(result["backend"])
        self.assertTrue(result["schema_check"])
        for skipped in ("database", "frontend", "build_backend", "build_web", "contract_standalone", "runtime", "postman", "browser"):
            self.assertFalse(skipped in result and result[skipped], skipped)

    def test_fast_check_only_runs_minimal_frontend(self):
        result = ci_plan.plan(
            event="pull_request",
            base=BASE,
            files=["infra/dev/check-fast.cjs", "infra/dev/check-fast.test.cjs"],
            has_contract_runner=True,
        )
        self.assertTrue(result["frontend"])
        self.assertTrue(result["fast_check_only"])
        for skipped in ("backend", "database", "build_backend", "build_web", "contract_standalone", "runtime", "postman", "browser"):
            self.assertFalse(result[skipped], skipped)

    def test_browser_driver_only_skips_backend_database_and_postman(self):
        result = ci_plan.plan(
            event="pull_request",
            base=BASE,
            files=["tests/journeys/delivery/delivery-browser.cjs"],
            has_contract_runner=True,
        )
        self.assertTrue(result["build_backend"])
        self.assertTrue(result["build_web"])
        self.assertTrue(result["runtime"])
        self.assertTrue(result["browser"])
        for skipped in ("backend", "database", "frontend", "postman", "contract_standalone"):
            self.assertFalse(result[skipped], skipped)

    def test_frontend_only_skips_backend_database_and_postman(self):
        result = ci_plan.plan(
            event="pull_request",
            base=BASE,
            files=["apps/customer/src/features/home/HomeScreen.tsx"],
            has_contract_runner=True,
        )
        self.assertTrue(result["frontend"])
        self.assertTrue(result["build_backend"])
        self.assertTrue(result["build_web"])
        self.assertTrue(result["runtime"])
        self.assertTrue(result["browser"])
        for skipped in ("backend", "database", "postman", "contract_standalone"):
            self.assertFalse(result[skipped], skipped)

    def test_internal_backend_only_skips_frontend_database_and_full_browser(self):
        result = ci_plan.plan(
            event="pull_request",
            base=BASE,
            files=["backend/internal/platform/money/rounding.go"],
            has_contract_runner=True,
        )
        self.assertTrue(result["backend"])
        self.assertTrue(result["build_backend"])
        self.assertTrue(result["contract_standalone"])
        self.assertTrue(result["runtime"])
        self.assertTrue(result["postman"])
        for skipped in ("database", "frontend", "build_web", "browser"):
            self.assertFalse(result[skipped], skipped)

    def test_workflow_change_fails_closed_to_full_matrix(self):
        result = ci_plan.plan(
            event="pull_request",
            base=BASE,
            files=[".github/workflows/product.yml"],
            has_contract_runner=True,
        )
        for key in ("backend", "database", "frontend", "build_backend", "build_web", "runtime", "postman", "browser"):
            self.assertTrue(result[key], key)

    def test_contract_standalone_disabled_when_runner_missing(self):
        result = ci_plan.plan(event="push", has_contract_runner=False)
        self.assertFalse(result["contract_standalone"])

    def test_manual_scopes(self):
        result = ci_plan.plan(event="workflow_dispatch", scope="backend", has_contract_runner=True)
        self.assertTrue(result["backend"])
        self.assertFalse(result["frontend"])
        self.assertFalse(result["runtime"])

        with self.assertRaises(ValueError):
            ci_plan.plan(event="workflow_dispatch", scope="unknown")


if __name__ == "__main__":
    unittest.main()
