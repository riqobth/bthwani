"""Live startup must reject an invalid interpreter before touching services."""
import os
from pathlib import Path
import subprocess
import shutil
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]


class LivePreflightTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.home = Path(self.temp.name) / "home"
        self.home.mkdir()
        self.root = Path(self.temp.name) / "product"
        # A regression must never reach the real checkout or its live services.
        (self.root / "infra/dev").mkdir(parents=True)
        for name in ("dev", "infra/dev/live.py", "infra/dev/build.py", "infra/dev/sql_sources.py"):
            shutil.copyfile(ROOT / name, self.root / name)
        self.env = {**os.environ, "HOME": str(self.home), "PATH": str(self.home / "empty-bin")}

    def run_up(self):
        return subprocess.run([sys.executable, str(self.root / "dev"), "live", "up", "captain"],
                              cwd=self.root, env=self.env, capture_output=True, text=True, timeout=10)

    def fake_node(self, path):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("#!/bin/sh\nprintf 'v0.0.0\\n'\n")
        path.chmod(0o700)

    def test_missing_explicit_node_fails_before_startup(self):
        self.env["BTHWANI_NODE"] = str(self.home / "missing/node")
        result = self.run_up()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Qualified Node v24.24.0 not found", result.stderr)
        self.assertNotIn("Traceback", result.stderr)

    def test_incompatible_node_fails_before_startup(self):
        path = self.home / "explicit/node"
        self.fake_node(path)
        self.env["BTHWANI_NODE"] = str(path)
        result = self.run_up()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Live development requires Node v24.24.0", result.stderr)
        self.assertNotIn("Traceback", result.stderr)

    def test_local_node_is_discovered_when_login_path_is_missing(self):
        self.env.pop("BTHWANI_NODE", None)
        self.fake_node(self.home / ".local/bin/node")
        result = self.run_up()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Live development requires Node v24.24.0", result.stderr)
        self.assertNotIn("Traceback", result.stderr)
