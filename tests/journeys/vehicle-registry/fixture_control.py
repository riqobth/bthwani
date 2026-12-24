"""Private, process-local controls for the disposable registry browser fixture."""

from contextlib import contextmanager
import os
import pathlib
import socketserver
import tempfile
import threading


@contextmanager
def registry_controls(h, operator_id):
    # Commands are fixed to this fixture's Operator. The browser receives
    # no database credentials or arbitrary SQL interface.
    if type(operator_id) is not int or not 1 <= operator_id <= 9007199254740991:
        raise ValueError("Invalid synthetic Operator")
    updates = {
        "revoke-registry": f"UPDATE fulfillment.vehicle_registry_reviewers SET active=false WHERE person_id={operator_id} AND active",
        "restore-registry": f"UPDATE fulfillment.vehicle_registry_reviewers SET active=true WHERE person_id={operator_id} AND NOT active",
        "suspend-operator": f"UPDATE operators.operators SET state='suspended' WHERE person_id={operator_id} AND state='active'",
        "restore-operator": f"UPDATE operators.operators SET state='active' WHERE person_id={operator_id} AND state='suspended'",
    }

    class Handler(socketserver.StreamRequestHandler):
        def handle(self):
            self.connection.settimeout(5)
            try:
                raw = self.rfile.readline(80)
                command = raw.decode("ascii").strip()
                query = updates.get(command) if raw.endswith(b"\n") else None
                if query is None:
                    self.wfile.write(b"error\n")
                    return
                count = h.sql(f"WITH changed AS ({query} RETURNING 1) SELECT count(*) FROM changed")
                self.wfile.write(b"ok\n" if count == "1" else b"error\n")
            except (OSError, ValueError, RuntimeError):
                self.wfile.write(b"error\n")

    with tempfile.TemporaryDirectory(prefix="bthwani-reg-") as directory:
        address = str(pathlib.Path(directory) / "control.sock")
        with socketserver.UnixStreamServer(address, Handler) as server:
            os.chmod(address, 0o600)
            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()
            try:
                yield address
            finally:
                server.shutdown()
                thread.join()
                # The isolated HTTP contract checks reuse the same Operator.
                h.sql(f"UPDATE operators.operators SET state='active' WHERE person_id={operator_id};"
                      f"UPDATE fulfillment.vehicle_registry_reviewers SET active=true WHERE person_id={operator_id}")
