import re
import unittest
from unittest.mock import patch
from types import SimpleNamespace
from pathlib import Path

from lifecycle import DATABASE_WAIT_SECONDS, database_start_command, wait_database_ready

ROOT = Path(__file__).resolve().parents[2]


class DatabaseStartupTests(unittest.TestCase):
    def test_wait_covers_postgres_recovery_and_health_retries(self):
        compose = (ROOT / "infra/dev/compose.yaml").read_text()
        health = compose.split("    healthcheck:", 1)[1].split("  identity:", 1)[0]
        start = int(re.search(r"start_period: (\d+)s", health)[1])
        interval = int(re.search(r"interval: (\d+)s", health)[1])
        retries = int(re.search(r"retries: (\d+)", health)[1])
        self.assertGreaterEqual(start, 120)
        self.assertGreater(DATABASE_WAIT_SECONDS, start + interval * retries)

    def test_compose_wait_is_bounded_and_preserves_volumes(self):
        command = database_start_command(("docker", "compose", "-p", "synthetic"))
        self.assertIn("--wait", command)
        self.assertEqual(command[command.index("--wait-timeout") + 1], str(DATABASE_WAIT_SECONDS))
        self.assertEqual(command[-1], "db")
        self.assertNotIn("--renew-anon-volumes", command)

    @patch("lifecycle.time.sleep")
    @patch("lifecycle.subprocess.run")
    def test_existing_database_can_recover_before_migrations(self, run, sleep):
        run.side_effect = [SimpleNamespace(returncode=1), SimpleNamespace(returncode=1),
                           SimpleNamespace(returncode=0)]
        self.assertTrue(wait_database_ready(("docker", "compose"), timeout=10))
        self.assertEqual(run.call_count, 3)
        self.assertEqual(sleep.call_count, 2)
        self.assertIn("pg_isready", run.call_args.args[0])
        self.assertNotIn("up", run.call_args.args[0])

    @patch("lifecycle.time.monotonic", side_effect=[0, 0, 1, 2])
    @patch("lifecycle.time.sleep")
    @patch("lifecycle.subprocess.run", return_value=SimpleNamespace(returncode=1))
    def test_unavailable_database_times_out(self, run, sleep, clock):
        self.assertFalse(wait_database_ready(("docker", "compose"), timeout=2))
        self.assertEqual(run.call_count, 1)
