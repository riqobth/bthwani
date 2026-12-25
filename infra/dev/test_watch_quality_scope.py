"""Quality tooling changes should use the focused frontend check in CI."""
import unittest

from runtime_journeys import product_scope


class QualityScopeTests(unittest.TestCase):
    def test_quality_watcher_selects_focused_checks(self):
        scope = product_scope("pull_request", "", ["infra/dev/watch-quality.cjs"], "base")
        self.assertTrue(scope["run_frontend"])
        self.assertTrue(scope["run_fast_check_only"])
        self.assertFalse(scope["run_runtime"])
        self.assertFalse(scope["run_browser"])

    def test_runtime_check_selects_tooling(self):
        scope = product_scope("pull_request", "", ["infra/dev/runtime_check.py"], "base")
        self.assertTrue(scope["run_tooling"])
        self.assertFalse(scope["run_runtime"])
        self.assertFalse(scope["run_browser"])
