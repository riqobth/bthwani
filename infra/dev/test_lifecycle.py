"""Owned local services recover from stale supervisors without duplication."""
import unittest
from pathlib import Path

from lifecycle import check_local_isolation_env, owned_failed_unit, service_start_action


class ServiceStartActionTests(unittest.TestCase):
    def test_stopped_service_starts(self):
        self.assertEqual(service_start_action(False, False), "start")

    def test_ready_service_is_reused(self):
        self.assertEqual(service_start_action(True, True), "reuse")

    def test_active_but_unready_service_is_restarted(self):
        self.assertEqual(service_start_action(True, False), "restart")


class FailedUnitOwnershipTests(unittest.TestCase):
    def test_reset_only_applies_to_the_failed_owned_transient_fragment(self):
        runtime = Path("/run/user/1001")
        name = "bthwani-live-7cf4ae679517-preview-operator.service"
        failed = {"LoadState": "loaded", "ActiveState": "failed", "Transient": "yes",
                  "FragmentPath": str(runtime / "systemd/transient" / name)}
        self.assertTrue(owned_failed_unit(name, failed, runtime))
        for key, wrong in [("LoadState", "not-found"), ("ActiveState", "active"),
                           ("Transient", "no"), ("FragmentPath", "/etc/systemd/user/" + name)]:
            with self.subTest(key=key):
                self.assertFalse(owned_failed_unit(name, {**failed, key: wrong}, runtime))


class LocalIsolationTests(unittest.TestCase):
    def test_rejects_external_fcm_configuration(self):
        self.assertIsNone(check_local_isolation_env({}))
        self.assertIsNone(check_local_isolation_env({"BTHWANI_FCM_PROJECT_ID": ""}))
        self.assertIn(
            "BTHWANI_FCM_PROJECT_ID",
            check_local_isolation_env({"BTHWANI_FCM_PROJECT_ID": "demo-project-123"}),
        )


if __name__ == "__main__":
    unittest.main()
