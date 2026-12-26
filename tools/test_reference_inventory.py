import importlib.util
import io
import json
import subprocess
import tempfile
import unittest
from pathlib import Path


spec = importlib.util.spec_from_file_location("reference_inventory", Path(__file__).with_name("reference-inventory.py"))
inventory = importlib.util.module_from_spec(spec)
spec.loader.exec_module(inventory)


class ReferenceInventoryTests(unittest.TestCase):
    def test_tracks_changes_and_deleted_paths_without_source_content(self):
        with tempfile.TemporaryDirectory() as directory:
            repo = Path(directory)

            def git(*args):
                return subprocess.check_output(["git", "-C", directory, *args], stderr=subprocess.DEVNULL)

            git("init")
            git("config", "user.name", "Fixture")
            git("config", "user.email", "fixture@example.invalid")
            path = repo / "screen with spaces.tsx"
            path.write_text("private fixture contents")
            git("add", ".")
            git("commit", "-m", "add")
            path.unlink()
            git("add", "-u")
            git("commit", "-m", "remove")
            output = io.BytesIO()
            inventory.inventory(output, "fixture", repo)
            records = [json.loads(line) for line in output.getvalue().splitlines()]
            changes = [r for r in records if r[0] == "change"]
            self.assertEqual({r[6] for r in changes}, {"A", "D"})
            self.assertEqual({r[3] for r in changes}, {path.name})
            self.assertTrue(all(r[9:] == ["interface", "inventoried", None] for r in changes))
            self.assertNotIn(b"private fixture contents", output.getvalue())

    def test_path_classification(self):
        self.assertEqual(inventory.kind("apps/customer/src/example.test.ts"), "test")
        self.assertEqual(inventory.kind("vendor/lib/file.go"), "generated-or-vendor")
        self.assertEqual(inventory.kind("docs/guide.md"), "documentation")
        self.assertEqual(inventory.kind("backend/query.sql"), "implementation")
        self.assertEqual(inventory.candidate_owner("apps/app-client/src/features/store-discovery/card.tsx"),
                         "backend/internal/modules/discovery")
        self.assertEqual(inventory.candidate_owner("apps/app-captain/src/features/unknown.tsx"),
                         "apps/captain/src/features")


if __name__ == "__main__":
    unittest.main()
