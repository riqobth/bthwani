import json
from pathlib import Path
import tempfile
import unittest

from verify_native_bundles import parse_args, verify_bundle


class NativeBundleVerification(unittest.TestCase):
    def test_platform_selection(self):
        self.assertIsNone(parse_args([]).platform)
        self.assertEqual(parse_args(["--platform", "android"]).platform, ["android"])

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.bundle = self.root / "entry.hbc"
        self.bundle.write_bytes(b"synthetic fixture")
        self.metadata("entry.hbc")

    def metadata(self, bundle, platform="android", bundler="metro"):
        (self.root / "metadata.json").write_text(json.dumps({
            "bundler": bundler, "fileMetadata": {platform: {"bundle": bundle}}
        }))

    def test_valid_metadata_and_artifact(self):
        size, digest = verify_bundle(self.root, "android")
        self.assertEqual(size, 17)
        self.assertEqual(len(digest), 64)

    def test_missing_or_empty_bundle(self):
        self.bundle.unlink()
        with self.assertRaises(ValueError):
            verify_bundle(self.root, "android")
        self.bundle.touch()
        with self.assertRaises(ValueError):
            verify_bundle(self.root, "android")

    def test_wrong_platform_or_bundler(self):
        with self.assertRaises(KeyError):
            verify_bundle(self.root, "ios")
        self.metadata("entry.hbc", bundler="other")
        with self.assertRaises(ValueError):
            verify_bundle(self.root, "android")

    def test_outside_or_non_native_path(self):
        for name in ("../entry.hbc", str(self.bundle), "entry.js"):
            with self.subTest(name=name), self.assertRaises(ValueError):
                self.metadata(name)
                verify_bundle(self.root, "android")
