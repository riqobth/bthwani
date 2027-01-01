import hashlib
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
        report.write_text("mode: atomic\ngithub.com/riqobth/bthwani/backend/internal/modules/logistics/parcel_captain.go:1.1,2.2 1 1\n")
        self.assertEqual(self.run_coverage("backend").returncode, 0)
        self.assertIn("backend/internal/modules/logistics/parcel_captain.go:", report.read_text())
        self.assertEqual(self.run_coverage("verify", "backend").returncode, 0)
        report.write_text(report.read_text() + "changed\n")
        self.assertNotEqual(self.run_coverage("verify", "backend").returncode, 0)

    def test_rejects_different_run_and_revision(self):
        report = self.coverage / "go.out"
        report.write_text("mode: atomic\ngithub.com/riqobth/bthwani/backend/internal/modules/logistics/parcel_captain.go:1.1,2.2 1 1\n")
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

    def test_rejects_unrelated_or_empty_reports_even_with_matching_digest(self):
        revision = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
        for name, content in (("unrelated.txt", b"synthetic"), ("go.out", b""),
                              ("go.out", b"not a coverage profile"),
                              ("go.out", b"mode: atomic\nbackend/missing.go:1.1,2.2 1 1\n"),
                              ("go.out", b"mode: atomic\nbackend/../backend/internal/modules/logistics/parcel_captain.go:1.1,2.2 1 1\n")):
            with self.subTest(name=name):
                (self.coverage / name).write_bytes(content)
                origin = {"revision": revision, "run": "123",
                          "reports": {name: hashlib.sha256(content).hexdigest()}}
                (self.coverage / "backend-origin.json").write_text(json.dumps(origin))
                self.assertNotEqual(self.run_coverage("verify", "backend").returncode, 0)

    def test_frontend_requires_all_unit_test_reports(self):
        revision = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
        content = b"SF:apps/customer/src/example.ts\nend_of_record\n"
        (self.coverage / "apps-customer.lcov").write_bytes(content)
        origin = {"revision": revision, "run": "123",
                  "reports": {"apps-customer.lcov": hashlib.sha256(content).hexdigest()}}
        (self.coverage / "frontend-origin.json").write_text(json.dumps(origin))
        self.assertNotEqual(self.run_coverage("verify", "frontend").returncode, 0)

    def test_frontend_rejects_malformed_report_with_matching_digest(self):
        revision = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
        reports = {}
        for base in ("apps", "packages"):
            for manifest in (ROOT / base).glob("*/package.json"):
                if "check:unit" not in json.loads(manifest.read_text()).get("scripts", {}):
                    continue
                name = f"{base}-{manifest.parent.name}.lcov"
                content = b"not an LCOV report"
                (self.coverage / name).write_bytes(content)
                reports[name] = hashlib.sha256(content).hexdigest()
        origin = {"revision": revision, "run": "123", "reports": reports}
        (self.coverage / "frontend-origin.json").write_text(json.dumps(origin))
        self.assertNotEqual(self.run_coverage("verify", "frontend").returncode, 0)


if __name__ == "__main__":
    unittest.main()
