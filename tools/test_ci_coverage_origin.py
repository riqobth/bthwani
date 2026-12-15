"""Coverage origin guards; no GitHub or real database required."""
import json
import os
import sys
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import ci_coverage_origin as origin
from ci_coverage_origin import REPORTS, create, verify


class CoverageOriginTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.directory = Path(tmp.name)
        self.source = {"repository": "owner/product", "run": "123",
                       "event": "pull_request", "commit": "commit", "tree": "tree", "workflow": "workflow"}
        self.environment = {"RUNNER_OS": "Linux", "ImageVersion": "test-image"}
        for reports in REPORTS.values():
            for name in reports:
                (self.directory / name).write_text("report " + name)
        for job in REPORTS:
            self.write(job, create(self.directory, job, self.source, "1", self.environment))

    def write(self, job, manifest):
        (self.directory / (job + "-origin.json")).write_text(json.dumps(manifest))

    def test_exact_reports_and_same_run_rerun(self):
        for job in REPORTS:
            self.assertEqual(verify(self.directory, job, self.source, "1")["attempt"], 1)
            self.assertEqual(verify(self.directory, job, self.source, "2")["attempt"], 1)

    def test_reject_different_repository_run_commit_tree_or_workflow(self):
        for key in self.source:
            with self.subTest(key=key), self.assertRaises(ValueError):
                verify(self.directory, "backend", {**self.source, key: "different"}, "1")

    def test_reject_report_change_or_missing_report(self):
        report = self.directory / "go-migrate.out"
        report.write_text("changed")
        with self.assertRaises(ValueError):
            verify(self.directory, "database", self.source, "1")
        report.unlink()
        with self.assertRaises(ValueError):
            verify(self.directory, "database", self.source, "1")

    def test_reject_empty_report(self):
        (self.directory / "python.xml").write_bytes(b"")
        with self.assertRaises(ValueError):
            create(self.directory, "backend", self.source, "1", self.environment)

    def test_reject_wrong_job_and_future_attempt(self):
        manifest = create(self.directory, "backend", self.source, "2", self.environment)
        self.write("database", manifest)
        with self.assertRaises(ValueError):
            verify(self.directory, "database", self.source, "2")
        self.write("backend", manifest)
        with self.assertRaises(ValueError):
            verify(self.directory, "backend", self.source, "1")

    def test_reject_extra_report_and_invalid_attempt(self):
        manifest = create(self.directory, "backend", self.source, "1", self.environment)
        manifest["reports"]["unqualified.out"] = "hash"
        self.write("backend", manifest)
        with self.assertRaises(ValueError):
            verify(self.directory, "backend", self.source, "1")
        with self.assertRaises(ValueError):
            create(self.directory, "backend", self.source, "0", self.environment)


    def test_identity_requires_actual_tested_commit(self):
        env = {"GITHUB_REPOSITORY": "owner/product", "GITHUB_RUN_ID": "123",
               "GITHUB_EVENT_NAME": "pull_request", "GITHUB_SHA": "commit"}
        with patch.dict(os.environ, env), patch.object(origin, "git", side_effect=["commit", "tree"]), patch.object(origin, "sha256", return_value="workflow"):
            self.assertEqual(origin.identity(), self.source)
        with patch.dict(os.environ, env), patch.object(origin, "git", return_value="other"):
            with self.assertRaises(ValueError):
                origin.identity()

    def test_cli_records_and_verifies_both_job_origins(self):
        with patch.dict(os.environ, {"GITHUB_RUN_ATTEMPT": "1"}), patch.object(origin, "identity", return_value=self.source), patch.object(origin.subprocess, "check_output", return_value="version\n"):
            for job in REPORTS:
                for action in ("record", "verify"):
                    with patch.object(sys, "argv", ["ci_coverage_origin.py", action, job, "--directory", str(self.directory)]):
                        origin.main()
                manifest = verify(self.directory, job, self.source, "1")
                self.assertEqual(manifest["environment"]["go"], "version")
                self.assertEqual(manifest["environment"]["python"], "version")
                if job == "database":
                    self.assertEqual(manifest["environment"]["docker"], "version")


if __name__ == "__main__":
    unittest.main()
