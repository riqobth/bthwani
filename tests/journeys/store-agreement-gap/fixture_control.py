"""Private, fixed commands for a disposable agreement-gap journey."""
from contextlib import contextmanager
import os
import pathlib
import socketserver
import tempfile
import threading
import uuid


@contextmanager
def agreement_controls(h, store_id, merchant_id, operator_id, future, current, on_gap):
    for value in (store_id, merchant_id, operator_id):
        if type(value) is not int or not 1 <= value <= 9007199254740991:
            raise ValueError("Invalid synthetic identity or Store")
    future, current = str(uuid.UUID(future)), str(uuid.UUID(current))
    errors = []

    def activate(version):
        count = h.sql(
            "WITH inserted AS (INSERT INTO finance.agreement_activations"
            "(version_id,store_id,currency,effective,activated_by,evidence_ref) "
            "SELECT id,store_id,currency,effective,"
            f"{operator_id},gen_random_uuid() FROM finance.store_agreement_versions "
            f"WHERE id='{version}' AND store_id={store_id} RETURNING 1) SELECT count(*) FROM inserted"
        )
        if count != "1":
            raise RuntimeError("Synthetic agreement activation failed")

    def access(revoke):
        value = "clock_timestamp()" if revoke else "NULL"
        predicate = "IS NULL" if revoke else "IS NOT NULL"
        count = h.sql(
            f"WITH changed AS (UPDATE identity.store_access_grants SET revoked_at={value} "
            f"WHERE store_id={store_id} AND person_id={merchant_id} AND revoked_at {predicate} "
            "RETURNING 1) SELECT count(*) FROM changed"
        )
        if count != "1":
            raise RuntimeError("Synthetic Store grant update failed")

    def apply(command):
        if command == "activate-future":
            activate(future)
            on_gap()
        elif command == "activate-current":
            activate(current)
        elif command == "revoke-merchant":
            access(True)
        elif command == "restore-merchant":
            access(False)
        else:
            raise ValueError("Unknown fixture command")

    class Handler(socketserver.StreamRequestHandler):
        def handle(self):
            self.connection.settimeout(10)
            try:
                raw = self.rfile.readline(80)
                if not raw.endswith(b"\n"):
                    raise ValueError("Invalid fixture command")
                apply(raw.decode("ascii").strip())
                self.wfile.write(b"ok\n")
            except Exception as exc:
                errors.append(exc)
                self.wfile.write(b"error\n")

    with tempfile.TemporaryDirectory(prefix="bthwani-gap-") as directory:
        address = str(pathlib.Path(directory) / "control.sock")
        with socketserver.UnixStreamServer(address, Handler) as server:
            os.chmod(address, 0o600)
            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()
            try:
                yield address, apply
                if errors:
                    raise RuntimeError("Synthetic agreement control failed") from errors[0]
            finally:
                server.shutdown()
                thread.join()
