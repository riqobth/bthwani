import pathlib
import sys
import unittest
import urllib.error
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / "tests/journeys/commerce-admin"))
from store_grant_fixture import scoped_store_grant_control


class StoreGrantFixtureTest(unittest.TestCase):
    def test_control_is_scoped_and_restores_on_failure(self):
        active = True
        statements = []

        def sql(statement):
            nonlocal active
            statements.append(statement)
            self.assertIn("person_id=1 AND store_id=42", statement)
            if statement.startswith("SELECT count"):
                return str(int(active))
            if "SET revoked_at=now()" in statement:
                self.assertTrue(active)
                active = False
            else:
                self.assertIn("SET revoked_at=NULL", statement)
                self.assertFalse(active)
                active = True
            return "1"

        def post(url):
            with urllib.request.urlopen(urllib.request.Request(url, method="POST"), timeout=5) as response:
                return response.status

        with self.assertRaisesRegex(ValueError, "test failure"):
            with scoped_store_grant_control(sql, 1, 42) as url:
                with self.assertRaises(urllib.error.HTTPError) as denied:
                    post(url + "/other")
                self.assertEqual(denied.exception.code, 404)
                self.assertEqual(post(url + "/revoke"), 204)
                self.assertFalse(active)
                self.assertEqual(post(url + "/revoke"), 204)
                raise ValueError("test failure")
        self.assertTrue(active)
        self.assertEqual(len(statements), 3)

    def test_rejects_unscoped_or_inactive_grants(self):
        with self.assertRaises(ValueError):
            with scoped_store_grant_control(lambda _: "1", 1, "42"):
                self.fail("unscoped grant was admitted")
        with self.assertRaises(RuntimeError):
            with scoped_store_grant_control(lambda _: "0", 1, 42):
                self.fail("inactive grant was admitted")


if __name__ == "__main__":
    unittest.main()
