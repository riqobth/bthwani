"""Live smoke checks reject broken responses and never follow redirects."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import threading
import unittest

from runtime_check import Probe, check_probe, smoke_probes


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        status, content_type, body = {
            "/stores": (200, "application/json", b"[]"),
            "/bad": (200, "application/json", b"not json"),
            "/object": (200, "application/json", b"{}"),
            "/denied": (401, "application/json", b"{}"),
            "/page": (200, "text/html", b"<!doctype html><html></html>"),
            "/redirect": (302, "text/plain", b""),
        }[self.path]
        self.send_response(status)
        self.send_header("Content-Type", content_type)
        if status == 302:
            self.send_header("Location", "/stores")
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


class RuntimeCheckTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        cls.thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.thread.start()
        cls.port = cls.server.server_port

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()
        cls.thread.join()

    def test_public_read_checks_status_and_json_shape(self):
        self.assertIsNone(check_probe(Probe("stores", self.port, "/stores", kind="array")))
        for path in ("/bad", "/object", "/denied", "/redirect"):
            with self.subTest(path=path):
                self.assertIsNotNone(check_probe(Probe("stores", self.port, path, kind="array")))

    def test_expected_denial_and_html_are_distinct(self):
        self.assertIsNone(check_probe(Probe("private", self.port, "/denied", status=401)))
        self.assertIsNone(check_probe(Probe("page", self.port, "/page", kind="html")))
        self.assertIsNotNone(check_probe(Probe("page", self.port, "/stores", kind="html")))

    def test_only_selected_roles_are_probed(self):
        apps = {"merchant": {"ui_port": 61101, "host": "merchant.localhost:60279"},
                "customer": {"ui_port": 61100, "host": "customer.localhost:60279"}}
        probes = smoke_probes(apps, ["merchant"], 60279, 60282, 60281, 60283)
        self.assertTrue(any(p.name == "merchant page" for p in probes))
        self.assertFalse(any("customer" in p.name for p in probes))
        self.assertTrue(any(p.path == "/public/stores" for p in probes))
        self.assertTrue(any(p.path == "/stores" and p.status == 401 for p in probes))


if __name__ == "__main__":
    unittest.main()
