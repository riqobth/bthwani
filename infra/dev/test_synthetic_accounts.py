from pathlib import Path
import stat
import tempfile
import unittest
from uuid import UUID

from synthetic_accounts import PERSON_IDS, provision_accounts


class SyntheticAccountsTests(unittest.TestCase):
    def test_all_roles_share_provisioning_and_reuse_credentials(self):
        with tempfile.TemporaryDirectory() as directory:
            state = Path(directory)
            statements, logins = [], []

            def register(email, password):
                logins.append((email, password))
                role = email.split("-", 1)[0]
                return UUID(int=PERSON_IDS[role])

            subjects = provision_accounts(PERSON_IDS, state, "merchant-password", register, statements.append)
            first = dict(logins)
            self.assertEqual(set(subjects), set(PERSON_IDS))
            for role in PERSON_IDS:
                self.assertEqual(stat.S_IMODE((state / f"{role}.txt").stat().st_mode), 0o600)
            self.assertEqual(first[next(email for email in first if email.startswith("merchant-"))], "merchant-password")
            provision_accounts(PERSON_IDS, state, "unused", register, statements.append)
            self.assertEqual(first, dict(logins))
            self.assertEqual(statements[0], statements[1])
            self.assertNotIn("UPDATE", statements[0])
            self.assertIn("Conflicting synthetic captain identity", statements[0])

    def test_only_requested_roles_are_provisioned(self):
        with tempfile.TemporaryDirectory() as directory:
            state = Path(directory)
            statements = []
            subjects = provision_accounts(["customer"], state, "unused", lambda *_: UUID(int=1), statements.append)
            self.assertEqual(set(subjects), {"customer"})
            self.assertEqual([p.name for p in state.iterdir()], ["customer.txt"])
            self.assertNotIn("fulfillment.captains", statements[0])


if __name__ == "__main__":
    unittest.main()
