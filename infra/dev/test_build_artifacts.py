import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

from build_artifacts import artifact_identity, build_if_changed


class BuildArtifactTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.source = self.root / "source"
        self.source.write_text("first")
        self.binary = self.root / "service"
        self.record = self.root / "service.hash"
        self.command = [sys.executable, "-c",
                        "from pathlib import Path; import sys; "
                        "Path(sys.argv[1]).write_bytes(Path(sys.argv[2]).read_bytes())",
                        "{output}", str(self.source)]

    def build(self, command=None):
        return build_if_changed(self.root, "service", [self.source], command or self.command)

    def test_reuse_requires_current_inputs_and_intact_binary(self):
        self.assertTrue(self.build())
        self.assertFalse(self.build())
        self.binary.write_text("corrupt")
        self.assertTrue(self.build())
        self.assertEqual(self.binary.read_text(), "first")
        self.record.write_text("invalid record")
        self.assertTrue(self.build())
        self.source.write_text("second")
        self.assertTrue(self.build())
        self.assertEqual(self.binary.read_text(), "second")
        self.assertEqual(len(json.loads(self.record.read_text())["binary"]), 64)
        self.assertFalse(self.build())

    def test_failed_or_changed_build_preserves_previous_artifact(self):
        self.assertTrue(self.build())
        previous = self.record.read_bytes()
        failing = [sys.executable, "-c", "from pathlib import Path; import sys; "
                   "Path(sys.argv[1]).write_text('partial'); sys.exit(1)", "{output}"]
        with self.assertRaises(subprocess.CalledProcessError):
            self.build(failing)
        changing = [sys.executable, "-c", "from pathlib import Path; import sys; "
                    "Path(sys.argv[1]).write_text('partial'); Path(sys.argv[2]).write_text('changed')",
                    "{output}", str(self.source)]
        with self.assertRaisesRegex(RuntimeError, "inputs changed"):
            self.build(changing)
        self.assertEqual(self.binary.read_text(), "first")
        self.assertEqual(self.record.read_bytes(), previous)
        self.assertEqual(list(self.root.glob(".build-*")), [])

    def test_new_source_during_build_is_detected(self):
        sources = lambda: sorted(self.root.glob("source*"))
        command = [sys.executable, "-c", "from pathlib import Path; import sys; "
                   "Path(sys.argv[1]).write_text('output'); Path(sys.argv[2]).write_text('new')",
                   "{output}", str(self.root / "source-added")]
        with self.assertRaisesRegex(RuntimeError, "inputs changed"):
            build_if_changed(self.root, "service", sources, command)
        self.assertFalse(self.binary.exists())
        self.assertFalse(self.record.exists())

    def test_replaced_binary_has_a_new_identity_even_with_identical_content(self):
        self.build()
        previous = artifact_identity(self.binary)
        replacement = self.root / "replacement"
        replacement.write_bytes(self.binary.read_bytes())
        replacement.replace(self.binary)
        self.assertNotEqual(previous, artifact_identity(self.binary))


if __name__ == "__main__":
    unittest.main()
