"""Live startup must reject an invalid interpreter before touching services."""
import os
import hashlib
from pathlib import Path
import subprocess
import shutil
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]


class LivePreflightTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="bthwani-live-preflight-")
        self.addCleanup(self.temp.cleanup)
        self.home = Path(self.temp.name) / "home"
        self.home.mkdir()
        self.root = Path(self.temp.name) / "product"
        # A regression must never reach the real checkout or its live services.
        (self.root / "infra/dev").mkdir(parents=True)
        for name in ("dev", "infra/dev/live.py", "infra/dev/build.py", "infra/dev/sql_sources.py"):
            shutil.copyfile(ROOT / name, self.root / name)
        self.env = {**os.environ, "HOME": str(self.home), "PATH": str(self.home / "empty-bin")}

    def run_up(self, *extra):
        return subprocess.run([sys.executable, str(self.root / "dev"), "live", "up", "captain", *extra],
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

    def test_invalid_profile_rejected_without_state_creation(self):
        result = self.run_up("--profile", "../outside")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("invalid local profile name", result.stderr)
        self.assertFalse((self.home / ".local/state/bthwani").exists())

    def test_selected_profile_isolated_from_original(self):
        base = self.home / ".local/state/bthwani" / hashlib.sha256(bytes(self.root)).hexdigest()[:12]
        base.mkdir(parents=True)
        (base / "active-profile").write_text("preview\n")
        (base / "applied").write_text("original schema")
        self.env["BTHWANI_NODE"] = str(self.home / "missing/node")
        result = self.run_up()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Local synthetic profile: preview", result.stdout)
        self.assertIn("Qualified Node v24.24.0 not found", result.stderr)
        self.assertEqual((base / "applied").read_text(), "original schema")
        self.assertTrue(base.with_name(base.name + "-preview").is_dir())
        result = self.run_up("--profile", "default")
        self.assertIn("Local synthetic profile: default", result.stdout)
        self.assertEqual((base / "active-profile").read_text(), "preview\n")

    def test_preserved_profile_blocks_start_before_services(self):
        base = self.home / ".local/state/bthwani" / hashlib.sha256(bytes(self.root)).hexdigest()[:12]
        base.mkdir(parents=True)
        (base / "preserved").touch()
        (base / "applied").write_text("saved schema")
        (base / "active-profile").write_text("preview\n")
        self.env["BTHWANI_NODE"] = str(self.home / "missing/node")
        blocked = self.run_up("--profile", "default")
        self.assertNotEqual(blocked.returncode, 0)
        self.assertIn("Profile default is preserved", blocked.stderr)
        self.assertNotIn("Qualified Node", blocked.stderr)
        self.assertEqual((base / "applied").read_text(), "saved schema")
        allowed = self.run_up()
        self.assertIn("Qualified Node v24.24.0 not found", allowed.stderr)
        self.assertNotIn("is preserved", allowed.stderr)

    def test_local_node_is_discovered_when_login_path_is_missing(self):
        self.env.pop("BTHWANI_NODE", None)
        self.fake_node(self.home / ".local/bin/node")
        result = self.run_up()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Live development requires Node v24.24.0", result.stderr)
        self.assertNotIn("Traceback", result.stderr)

    def test_status_uses_only_selected_development_service(self):
        bin_dir = self.home / "empty-bin"
        bin_dir.mkdir()
        log = self.home / "systemctl.log"
        for command, body in {
            "systemctl": "printf '%s\n' \"$@\" > \"$LIVE_TEST_LOG\"\nexit 3\n",
            "docker": "exit 0\n",
        }.items():
            script = bin_dir / command
            script.write_text("#!/bin/sh\n" + body)
            script.chmod(0o700)
        self.env["LIVE_TEST_LOG"] = str(log)
        result = subprocess.run(
            [sys.executable, str(self.root / "dev"), "live", "status", "merchant", "--profile", "preview"],
            cwd=self.root, env=self.env, capture_output=True, text=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr)
        checkout = hashlib.sha256(bytes(self.root)).hexdigest()[:12]
        self.assertEqual(log.read_text().splitlines(), [
            "--user", "is-active", "--quiet",
            f"bthwani-live-{checkout}-preview-merchant.service",
        ])
        self.assertIn("merchant stopped", result.stdout)

    def test_unknown_service_rejected_before_invoking_services(self):
        result = subprocess.run(
            [sys.executable, str(self.root / "dev"), "live", "status", "unknown-service"],
            cwd=self.root, env=self.env, capture_output=True, text=True, timeout=10)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("invalid choice", result.stderr)
        self.assertFalse((self.home / ".local/state/bthwani").exists())
