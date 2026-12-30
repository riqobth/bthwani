import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from toolchain import configure, executable_status, version_status


class ToolchainTests(unittest.TestCase):
    def test_missing_and_non_executable_paths_are_reported(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "tool"
            self.assertEqual(executable_status(str(path)), "missing")
            path.write_text("not executable")
            self.assertEqual(executable_status(str(path)), "not executable")
            link = Path(directory) / "broken"
            link.symlink_to(Path(directory) / "missing")
            self.assertEqual(executable_status(str(link)), "broken link")

    def test_version_mismatch_and_failure_are_reported(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "tool"
            path.write_text("#!/bin/sh\necho v2.0.0\n")
            path.chmod(0o755)
            self.assertEqual(version_status(str(path), ["version"], "v1.0.0"), "version mismatch (v2.0.0)")
            self.assertIsNone(version_status(str(path), ["version"], "v2.0.0"))
            path.write_text("#!/bin/sh\nexit 1\n")
            self.assertEqual(version_status(str(path), ["version"], "v2.0.0"), "version command failed")

    def test_named_override_resolves_from_path(self):
        from toolchain import absolute_command
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "sample-tool"
            path.write_text("#!/bin/sh\nexit 0\n")
            path.chmod(0o755)
            with patch.dict(os.environ, {"PATH": directory}):
                self.assertEqual(absolute_command("sample-tool"), str(path))


    def test_configure_adds_tool_directories_for_child_scripts(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "backend").mkdir()
            (root / "backend/go.mod").write_text("module example\ngo 1.27.5\n")
            (root / "backend/sqlc-version").write_text("1.31.1")
            (root / "package.json").write_text('{"packageManager":"pnpm@12.27.0"}')
            for name in ("node", "go"):
                tool = root / name / "bin" / name
                tool.parent.mkdir(parents=True)
                tool.write_text("#!/bin/sh\nexit 0\n")
                tool.chmod(0o755)
            with patch.dict(os.environ, {
                "HOME": directory, "PATH": "/usr/bin:/bin",
                "BTHWANI_NODE": str(root / "node/bin/node"),
                "BTHWANI_GO": str(root / "go/bin/go"),
            }, clear=True):
                configure(root)
                self.assertEqual(os.environ["PATH"].split(os.pathsep)[:2],
                                 [str(root / "node/bin"), str(root / "go/bin")])
                self.assertIn("sqlc-1.31.1", os.environ["BTHWANI_SQLC"])


if __name__ == "__main__":
    unittest.main()
