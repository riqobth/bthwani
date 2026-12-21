import pathlib
import sys
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))

from harness import (
    RuntimeHarness,
    SyntheticIdentity,
    free_loopback_port,
    redact_diagnostic,
    token_headers,
)


class HarnessUnitTest(unittest.TestCase):
    def test_redact_diagnostic_strips_secrets_and_dsns(self):
        raw = "error connecting postgres://postgres:supersecret@127.0.0.1:5432/stores token=0123456789abcdef0123456789abcdef"
        safe = redact_diagnostic(raw)
        self.assertNotIn("supersecret", safe)
        self.assertNotIn("0123456789abcdef0123456789abcdef", safe)
        self.assertIn("[dsn redacted]", safe)
        self.assertIn("[redacted]", safe)

    def test_free_loopback_port_returns_valid_ephemeral_port(self):
        port = free_loopback_port()
        self.assertGreater(port, 0)
        self.assertLessEqual(port, 65535)

    def test_synthetic_identity_and_token_headers(self):
        ident = SyntheticIdentity("subj-1", "tok-1", "a@example.invalid", "pw")
        self.assertEqual(ident.headers, {"X-Session-Token": "tok-1"})
        self.assertEqual(token_headers("tok-2"), {"X-Session-Token": "tok-2"})

    def test_harness_instances_are_isolated(self):
        root = pathlib.Path(__file__).resolve().parents[3]
        first = RuntimeHarness(root)
        second = RuntimeHarness(root)
        self.assertNotEqual(first.tag, second.tag)
        self.assertNotEqual(first.db_name, second.db_name)
        self.assertNotEqual(first.db_password, second.db_password)
        self.assertNotEqual(first.network_name, second.network_name)


if __name__ == "__main__":
    unittest.main()
