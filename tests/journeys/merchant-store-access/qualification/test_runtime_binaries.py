import os
import pathlib
import tempfile
import unittest
from unittest.mock import patch

from runtime_binaries import runtime_binary


class RuntimeBinaries(unittest.TestCase):
    def test_same_run_artifacts_need_no_compiler(self):
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            for name in ("synthetic-payment-provider", "mail-sink", "recovery-gateway"):
                binary = root / name
                binary.touch()
                binary.chmod(0o700)
                with patch.dict(os.environ, {"BTHWANI_QUALIFICATION_BIN_DIR": directory}, clear=True):
                    with patch("runtime_binaries.subprocess.run") as run:
                        self.assertEqual(runtime_binary(name, root, "source", cwd=root), binary)
                        run.assert_not_called()

    def test_missing_artifact_fails_without_rebuilding(self):
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            with patch.dict(os.environ, {"BTHWANI_QUALIFICATION_BIN_DIR": directory}, clear=True):
                with patch("runtime_binaries.subprocess.run") as run:
                    with self.assertRaisesRegex(RuntimeError, "missing or non-executable"):
                        runtime_binary("mail-sink", root, "source", cwd=root)
                    run.assert_not_called()

    def test_local_build_uses_explicit_compiler_and_linux_target(self):
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            with patch.dict(os.environ, {"BTHWANI_GO": "/qualified/go"}, clear=True):
                with patch("runtime_binaries.subprocess.run") as run:
                    self.assertEqual(runtime_binary("mail-sink", root, "source", cwd=root, linux=True),
                                     root / "mail-sink")
                    self.assertEqual(run.call_args.args[0][:3], ["/qualified/go", "build", "-mod=readonly"])
                    self.assertEqual(run.call_args.kwargs["env"]["GOOS"], "linux")
                    self.assertEqual(run.call_args.kwargs["env"]["CGO_ENABLED"], "0")
