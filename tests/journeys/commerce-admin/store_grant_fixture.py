"""Loopback-only control of one synthetic Store grant during a browser test."""

from contextlib import contextmanager
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import secrets
import threading


@contextmanager
def scoped_store_grant_control(sql, person_id, store_id):
    if not all(type(value) is int and value > 0 for value in (person_id, store_id)):
        raise ValueError("Invalid synthetic grant identity")
    scope = f"person_id={person_id} AND store_id={store_id}"
    if sql(f"SELECT count(*) FROM identity.store_access_grants WHERE {scope} AND revoked_at IS NULL") != "1":
        raise RuntimeError("Synthetic Store grant is not active")
    secret = secrets.token_urlsafe(32)
    lock = threading.Lock()
    revoked = False

    def change(revoke):
        nonlocal revoked
        with lock:
            if revoked == revoke:
                return
            value = "now()" if revoke else "NULL"
            condition = "IS NULL" if revoke else "IS NOT NULL"
            changed = sql(f"WITH changed AS (UPDATE identity.store_access_grants SET revoked_at={value} "
                          f"WHERE {scope} AND revoked_at {condition} RETURNING 1) SELECT count(*) FROM changed")
            if changed != "1":
                raise RuntimeError("Synthetic Store grant changed unexpectedly")
            revoked = revoke

    class Handler(BaseHTTPRequestHandler):
        def do_POST(self):
            if self.headers.get("Content-Length", "0") != "0":
                self.send_error(400)
                return
            if self.path not in (f"/{secret}/revoke", f"/{secret}/restore"):
                self.send_error(404)
                return
            try:
                change(self.path.endswith("/revoke"))
            except RuntimeError:
                self.send_error(500)
                return
            self.send_response(204)
            self.end_headers()

        def log_message(self, *_args):
            pass

    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        yield f"http://127.0.0.1:{server.server_port}/{secret}"
    finally:
        server.shutdown()
        server.server_close()
        thread.join()
        change(False)
