"""Owned local services recover from stale supervisors without duplication."""
import unittest

from lifecycle import service_start_action


class ServiceStartActionTests(unittest.TestCase):
    def test_stopped_service_starts(self):
        self.assertEqual(service_start_action(False, False), "start")

    def test_ready_service_is_reused(self):
        self.assertEqual(service_start_action(True, True), "reuse")

    def test_active_but_unready_service_is_restarted(self):
        self.assertEqual(service_start_action(True, False), "restart")


if __name__ == "__main__":
    unittest.main()
