import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import docker_tests


class DockerTestLifecycleTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.directory = Path(self.temporary.name)
        self.paths = patch.object(docker_tests, "lease_directory", return_value=self.directory)
        self.paths.start()
        self.addCleanup(self.paths.stop)

    def test_reaper_skips_active_lease_and_removes_abandoned_container(self):
        active = "a" * 32
        abandoned = "b" * 32
        with docker_tests.register_lease(active):
            (self.directory / (abandoned + ".lock")).touch()
            calls = []

            def docker(*args, **kwargs):
                calls.append(args)
                if args[0] == "ps":
                    return f"container-active {active}\ncontainer-old {abandoned}\n"
                return ""

            with patch.object(docker_tests, "docker", side_effect=docker):
                self.assertEqual(docker_tests.reap(), 1)
            self.assertTrue((self.directory / (active + ".lock")).exists())
            self.assertFalse((self.directory / (abandoned + ".lock")).exists())
            self.assertIn(("rm", "--force", "--volumes", "container-old"), calls)
            self.assertFalse(any("container-active" in call for call in calls))

    def test_failed_removal_keeps_the_lease_for_retry(self):
        lease = "c" * 32
        (self.directory / (lease + ".lock")).touch()

        def docker(*args, **kwargs):
            if args[0] == "ps":
                return f"container-old {lease}\n"
            raise RuntimeError("Docker unavailable")

        with patch.object(docker_tests, "docker", side_effect=docker):
            with self.assertRaisesRegex(RuntimeError, "Docker unavailable"):
                docker_tests.reap()
        self.assertTrue((self.directory / (lease + ".lock")).exists())

    def test_container_listing_preserves_the_formatted_lease(self):
        lease = "d" * 32
        with patch.object(docker_tests, "docker", return_value=f"container {lease}") as docker:
            self.assertEqual(docker_tests.containers(), {lease: ["container"]})
        args = docker.call_args.args
        self.assertIn("--format", args)
        self.assertNotIn("--quiet", args)


if __name__ == "__main__":
    unittest.main()
