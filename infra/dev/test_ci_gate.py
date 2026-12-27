import unittest

from ci_gate import gate_errors
from ci_scope import SCOPES


class ProductGateTests(unittest.TestCase):
    def evidence(self, selected=()):
        outputs = {scope: str(scope in selected).lower() for scope in SCOPES}
        jobs = {"scope": {"result": "success", "outputs": outputs}}
        for name in ("tooling", "backend", "database", "frontend"):
            active = name in selected or (name == "frontend" and "typecheck" in selected)
            jobs[name] = {"result": "success" if active else "skipped"}
        return jobs

    def test_selected_and_skipped_jobs(self):
        for scopes in ((), SCOPES, ("typecheck",), ("database", "backend")):
            self.assertEqual(gate_errors(self.evidence(scopes)), [])

    def test_failure_cancellation_and_unexpected_skip_fail(self):
        for result in ("failure", "cancelled", "skipped"):
            jobs = self.evidence(("backend",))
            jobs["backend"]["result"] = result
            self.assertTrue(gate_errors(jobs))

    def test_missing_scope_or_output_fails_closed(self):
        jobs = self.evidence()
        del jobs["scope"]["outputs"]["database"]
        self.assertTrue(gate_errors(jobs))
        jobs["scope"]["result"] = "failure"
        self.assertTrue(gate_errors(jobs))
