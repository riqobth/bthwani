import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from toolchain import configure, doctor, executable_status, shell_companion_status, version_status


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
                self.assertEqual(os.environ["BTHWANI_GOFMT"], str(root / "go/bin/gofmt"))
                self.assertIn("sqlc-1.31.1", os.environ["BTHWANI_SQLC"])

    def test_shell_companion_status_checks_path_and_resolved_target(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            versioned_gofmt = root / "toolchain/go1.27.5/bin/gofmt"
            versioned_gofmt.parent.mkdir(parents=True)
            versioned_gofmt.write_text("#!/bin/sh\nexit 0\n")
            versioned_gofmt.chmod(0o755)
            active_link = root / "toolchain/go"
            active_link.symlink_to("go1.27.5")
            bin_dir = root / "bin"
            bin_dir.mkdir()

            self.assertEqual(
                shell_companion_status("gofmt", str(versioned_gofmt), str(bin_dir)),
                "missing from shell PATH",
            )

            other_gofmt = root / "other/gofmt"
            other_gofmt.parent.mkdir(parents=True)
            other_gofmt.write_text("#!/bin/sh\nexit 0\n")
            other_gofmt.chmod(0o755)
            entry = bin_dir / "gofmt"
            entry.symlink_to(other_gofmt)
            status = shell_companion_status("gofmt", str(versioned_gofmt), str(bin_dir))
            self.assertIn(str(other_gofmt.resolve()), status)
            self.assertIn(str(versioned_gofmt.resolve()), status)

            entry.unlink()
            entry.symlink_to(active_link / "bin/gofmt")
            self.assertIsNone(shell_companion_status("gofmt", str(versioned_gofmt), str(bin_dir)))

    def test_doctor_checks_gofmt_against_pre_configure_path(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "backend").mkdir()
            (root / "backend/go.mod").write_text("module example\ngo 1.27.5\n")
            (root / "backend/sqlc-version").write_text("1.31.1")
            (root / "package.json").write_text('{"packageManager":"pnpm@12.27.0"}')

            def make_exec(path, output=""):
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(f"#!/bin/sh\necho '{output}'\n")
                path.chmod(0o755)
                return path

            go_bin = make_exec(root / "toolchain/go1.27.5/bin/go", "go version go1.27.5 linux/amd64")
            gofmt_bin = make_exec(root / "toolchain/go1.27.5/bin/gofmt")
            pnpm_bin = make_exec(root / "toolchain/pnpm/pnpm", "12.27.0")
            node_bin = make_exec(root / "toolchain/node/bin/node", "v24.0.0")
            sqlc_bin = make_exec(root / "toolchain/sqlc/sqlc", "v1.31.1")
            oapi_bin = make_exec(root / "toolchain/oapi/oapi-codegen", "v2.9.0")
            ts_oapi_bin = make_exec(root / "toolchain/ts-oapi/openapi-typescript", "7.0.0")
            air_bin = make_exec(root / "toolchain/air", "v1.0.0")
            caller_bin = root / "caller-bin"
            caller_bin.mkdir()

            base_env = {
                "HOME": directory,
                "PATH": str(caller_bin),
                "BTHWANI_GO": str(go_bin),
                "BTHWANI_PNPM": str(pnpm_bin),
                "BTHWANI_NODE": str(node_bin),
                "BTHWANI_SQLC": str(sqlc_bin),
                "BTHWANI_OAPI": str(oapi_bin),
                "BTHWANI_TS_OPENAPI": str(ts_oapi_bin),
                "BTHWANI_AIR": str(air_bin),
            }
            with patch.dict(os.environ, base_env, clear=True):
                configure(root)
                self.assertEqual(doctor(root), 1)

            (caller_bin / "gofmt").symlink_to(gofmt_bin)
            with patch.dict(os.environ, base_env, clear=True):
                configure(root)
                self.assertEqual(doctor(root), 0)


if __name__ == "__main__":
    unittest.main()
