import unittest
from unittest.mock import Mock, call

from lifecycle import stop_compose


class ComposeLifecycleTests(unittest.TestCase):
    def test_full_stop_releases_networks_without_removing_named_volumes(self):
        run = Mock()
        compose = ["docker", "compose", "-p", "owned-profile"]
        stop_compose(compose, run)
        self.assertEqual(run.call_args_list, [
            call(*compose, "rm", "--stop", "--force", "--volumes"),
            call(*compose, "down", "--remove-orphans"),
        ])

    def test_failed_container_removal_does_not_continue_to_down(self):
        run = Mock(side_effect=RuntimeError("Docker unavailable"))
        with self.assertRaises(RuntimeError):
            stop_compose(["docker", "compose"], run)
        self.assertEqual(run.call_count, 1)


if __name__ == "__main__":
    unittest.main()
