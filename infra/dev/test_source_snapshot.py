"""The local qualification must consume current source, not local artifacts."""
from pathlib import Path
import subprocess
import tempfile
import unittest

from source_snapshot import INPUTS, source_files


class SourceSnapshotTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        subprocess.run(["git", "init", "-q", str(self.root)], check=True)
        self.put(".gitignore", ".env\nnode_modules/\ndist/\n/backend/idstore-config-*/\n")
        for name in INPUTS[:4]:
            self.put(name)
        self.put("backend/owner.go", "original")
        self.git("add", ".")
        self.put("backend/owner.go", "edited")

    def put(self, name, content="source"):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content)
        return path

    def git(self, *args):
        subprocess.run(["git", "-C", str(self.root), *args], check=True)

    def test_current_sources_and_new_nonignored_files(self):
        self.put("packages/new/src.ts")
        self.put("apps/merchant/new.tsx")
        self.put("unrelated.txt")
        self.put("tests/journeys/inventory/verify.py")
        self.put("infra/dev/expo-native-config.cjs")
        sql_tools = ("tools/generate-sqlc.py", "infra/dev/build.py", "infra/dev/sql_sources.py",
                     "infra/dev/sqlc_schema.py")
        for tool in sql_tools:
            self.put(tool)
        files = source_files(self.root)
        self.assertIn(Path("backend/owner.go"), files)
        self.assertEqual((self.root / "backend/owner.go").read_text(), "edited")
        self.assertIn(Path("packages/new/src.ts"), files)
        self.assertIn(Path("apps/merchant/new.tsx"), files)
        self.assertNotIn(Path("unrelated.txt"), files)
        self.assertIn(Path("tests/journeys/inventory/verify.py"), files)
        self.assertIn(Path("infra/dev/expo-native-config.cjs"), files)
        self.assertTrue(set(map(Path, sql_tools)).issubset(files))

    def test_ignored_local_artifacts_are_not_snapshot_inputs(self):
        names = ("backend/.env", "backend/idstore-config-abc/kratos.json",
                 "apps/customer/node_modules/pkg/index.js", "apps/merchant/dist/index.html")
        for name in names:
            self.put(name)
        self.assertTrue(set(map(Path, names)).isdisjoint(source_files(self.root)))

    def test_tracked_deletion_and_required_inputs(self):
        (self.root / "backend/owner.go").unlink()
        self.assertNotIn(Path("backend/owner.go"), source_files(self.root))
        (self.root / "pnpm-lock.yaml").unlink()
        with self.assertRaisesRegex(ValueError, "Missing required"):
            source_files(self.root)

    def test_symlink_not_followed(self):
        (self.root / "backend/link.go").symlink_to(self.root / "package.json")
        with self.assertRaisesRegex(ValueError, "regular files"):
            source_files(self.root)
