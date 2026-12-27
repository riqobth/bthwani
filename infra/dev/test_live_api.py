from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import live_api


class LiveAPITests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        root = Path(self.temp.name)
        self.binary = root / "backend"
        self.record = root / "backend.build.json"
        self.candidate = root / "candidate"
        self.applied = root / "applied"
        self.binary.write_bytes(b"previous")
        self.applied.write_bytes(b"schema")
        live_api.record_build(self.binary, self.record, self.applied)
        for name, value in (("BINARY", self.binary), ("RECORD", self.record), ("CANDIDATE", self.candidate)):
            patcher = patch.object(live_api, name, value)
            patcher.start()
            self.addCleanup(patcher.stop)

    def test_run_requires_matching_binary_and_applied_schema(self):
        self.assertTrue(live_api.verified(self.binary, self.record, self.applied))
        self.applied.write_bytes(b"new schema")
        self.assertFalse(live_api.verified(self.binary, self.record, self.applied))
        self.applied.write_bytes(b"schema")
        self.binary.write_bytes(b"changed")
        self.assertFalse(live_api.verified(self.binary, self.record, self.applied))

    @patch.object(live_api, "listener_running", return_value=True)
    @patch.object(live_api.signal, "pause", side_effect=KeyboardInterrupt)
    @patch.object(live_api.subprocess, "run", side_effect=subprocess.CalledProcessError(1, "build"))
    def test_failed_build_keeps_running_binary_and_waits_for_next_edit(self, _run, pause, _listener):
        with self.assertRaises(KeyboardInterrupt):
            live_api.build_candidate(self.applied)
        pause.assert_called_once()
        self.assertEqual(self.binary.read_bytes(), b"previous")
        self.assertTrue(live_api.verified(self.binary, self.record, self.applied))

    @patch.object(live_api, "listener_running", return_value=False)
    @patch.object(live_api.subprocess, "run", side_effect=subprocess.CalledProcessError(1, "build"))
    def test_failed_cold_build_exits_without_publishing(self, _run, _listener):
        with self.assertRaises(SystemExit):
            live_api.build_candidate(self.applied)
        self.assertEqual(self.binary.read_bytes(), b"previous")

    def test_success_publishes_only_for_unchanged_schema(self):
        def run(command, **kwargs):
            if command[0] == "go":
                self.candidate.write_bytes(b"next")
        with patch.object(live_api.subprocess, "run", side_effect=run), \
                patch.object(live_api, "check_schema", return_value=b"schema"):
            live_api.build_candidate(self.applied)
        self.assertEqual(self.binary.read_bytes(), b"next")
        self.assertTrue(live_api.verified(self.binary, self.record, self.applied))

    @patch.object(live_api, "listener_running", return_value=False)
    def test_schema_change_during_build_never_publishes(self, _listener):
        def run(command, **kwargs):
            if command[0] == "go":
                self.candidate.write_bytes(b"next")
        with patch.object(live_api.subprocess, "run", side_effect=run), \
                patch.object(live_api, "check_schema", return_value=b"changed"):
            with self.assertRaises(SystemExit):
                live_api.build_candidate(self.applied)
        self.assertEqual(self.binary.read_bytes(), b"previous")
        self.assertFalse(self.candidate.exists())
        self.assertTrue(live_api.verified(self.binary, self.record, self.applied))


if __name__ == "__main__":
    unittest.main()
