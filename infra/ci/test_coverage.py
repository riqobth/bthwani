import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[2]


class CoverageOriginTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.coverage = Path(self.directory.name)
        self.env = {**os.environ, "BTHWANI_COVERAGE_DIR": str(self.coverage), "GITHUB_RUN_ID": "123"}

    def run_coverage(self, *args, env=None):
        return subprocess.run(
            ["python3", "-B", "tools/ci-coverage.py", *args], cwd=ROOT,
            env=env or self.env, capture_output=True, text=True,
        )

    def test_backend_origin_and_tampering(self):
        report = self.coverage / "go.out"
        report.write_text("mode: atomic\ngithub.com/riqobth/bthwani/backend/example.go:1.1,2.2 1 1\n")
        self.assertEqual(self.run_coverage("backend").returncode, 0)
        self.assertIn("backend/example.go:", report.read_text())
        self.assertEqual(self.run_coverage("verify", "backend").returncode, 0)
        report.write_text(report.read_text() + "changed\n")
        self.assertNotEqual(self.run_coverage("verify", "backend").returncode, 0)

    def test_rejects_different_run_and_revision(self):
        report = self.coverage / "go.out"
        report.write_text("mode: atomic\ngithub.com/riqobth/bthwani/backend/example.go:1.1,2.2 1 1\n")
        self.assertEqual(self.run_coverage("backend").returncode, 0)
        self.assertNotEqual(self.run_coverage("verify", "backend", env={**self.env, "GITHUB_RUN_ID": "456"}).returncode, 0)
        origin = self.coverage / "backend-origin.json"
        data = json.loads(origin.read_text())
        data["revision"] = "wrong"
        origin.write_text(json.dumps(data))
        self.assertNotEqual(self.run_coverage("verify", "backend").returncode, 0)

    def test_rejects_empty_and_unexpected_profiles(self):
        report = self.coverage / "go.out"
        report.write_text("mode: atomic\n")
        self.assertNotEqual(self.run_coverage("backend").returncode, 0)
        report.write_text("mode: atomic\nother/file.go:1.1,2.2 1 1\n")
        self.assertNotEqual(self.run_coverage("backend").returncode, 0)


if __name__ == "__main__":
    unittest.main()
