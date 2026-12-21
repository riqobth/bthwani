from pathlib import Path
import tempfile
import unittest

from journey_cache import (
    fingerprint_inputs,
    load_records,
    partition_cached,
    resolve_cache_path,
    save_records,
)


class JourneyCacheTest(unittest.TestCase):
    def setUp(self):
        self.files = [
            "package.json",
            "pnpm-lock.yaml",
            "backend/cmd/api/main.go",
            "apps/operator/src/features/support/SupportPanel.tsx",
            "apps/customer/src/features/discovery/FavoriteStores.tsx",
        ]
        self.hashes = {f: "h-" + f for f in self.files}

    def test_unrelated_owner_change_does_not_invalidate_other_journey(self):
        fav_before = fingerprint_inputs("favorites", self.files, self.hashes.get, "linux-x64")
        sup_before = fingerprint_inputs("support", self.files, self.hashes.get, "linux-x64")
        updated = dict(self.hashes)
        updated["apps/operator/src/features/support/SupportPanel.tsx"] = "changed"
        fav_after = fingerprint_inputs("favorites", self.files, updated.get, "linux-x64")
        sup_after = fingerprint_inputs("support", self.files, updated.get, "linux-x64")
        self.assertEqual(fav_before, fav_after)
        self.assertNotEqual(sup_before, sup_after)

    def test_shared_input_or_env_change_invalidates_every_journey(self):
        fav_before = fingerprint_inputs("favorites", self.files, self.hashes.get, "linux-x64")
        updated = dict(self.hashes)
        updated["backend/cmd/api/main.go"] = "changed"
        self.assertNotEqual(fav_before, fingerprint_inputs("favorites", self.files, updated.get, "linux-x64"))
        self.assertNotEqual(fav_before, fingerprint_inputs("favorites", self.files, self.hashes.get, "linux-arm64"))

    def test_unknown_journey_and_corrupt_cache_fail_safe(self):
        with self.assertRaises(ValueError):
            fingerprint_inputs("not-a-journey", self.files, self.hashes.get)
        with tempfile.TemporaryDirectory() as td:
            cache = Path(td) / "cache.json"
            cache.write_text("{corrupt", encoding="utf-8")
            self.assertEqual(load_records(cache), {})
            save_records(cache, {"favorites": "a" * 64, "invalid": "b" * 64})
            self.assertEqual(load_records(cache), {"favorites": "a" * 64})

    def test_partition_cached_reuses_only_exact_matches(self):
        current = {"favorites": "a" * 64, "support": "b" * 64}
        cached = {"favorites": "a" * 64, "support": "c" * 64}
        run_now, reused = partition_cached(["favorites", "support"], current, cached)
        self.assertEqual(run_now, ["support"])
        self.assertEqual(reused, ["favorites"])

    def test_cache_path_validation_blocks_traversal_and_non_json(self):
        for bad in ("../evil.json", "/etc/passwd.json", "/tmp/cache.txt", "a\0b.json"):
            with self.assertRaises(ValueError):
                resolve_cache_path(bad)
        with tempfile.TemporaryDirectory() as td:
            link = Path(td) / "link.json"
            target = Path(td) / "target.json"
            target.write_text("{}", encoding="utf-8")
            link.symlink_to(target)
            with self.assertRaises(ValueError):
                resolve_cache_path(str(link))


if __name__ == "__main__":
    unittest.main()
