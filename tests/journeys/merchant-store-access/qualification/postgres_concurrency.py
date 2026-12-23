"""Helpers for lock-observed tests against the disposable qualification database."""
import subprocess
import time
from pathlib import Path


class DisposablePostgres:
    def __init__(self, container):
        self.container = container
        self.base = ["docker", "exec", "-i", container, "psql", "-XqAt", "-v", "ON_ERROR_STOP=1", "-U", "postgres", "-d", "stores"]
        self.workers = []

    def query(self, statement):
        return subprocess.run(self.base + ["-c", statement], capture_output=True, text=True, timeout=15, check=True).stdout.strip()

    def fixture(self, path):
        subprocess.run(self.base, input=Path(path).read_text(), capture_output=True, text=True, timeout=20, check=True)

    def worker(self, name, statement):
        process = subprocess.Popen(
            ["docker", "exec", "-i", "-e", "PGAPPNAME=" + name, self.container, *self.base[4:], "-c", statement],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
        )
        self.workers.append(process)
        return process

    def wait_event(self, name, condition):
        deadline = time.monotonic() + 8
        while time.monotonic() < deadline:
            if self.query(f"SELECT count(*) FROM pg_stat_activity WHERE application_name='{name}' AND {condition}") == "1":
                return
            time.sleep(0.05)
        raise AssertionError("Expected database wait was not observed: " + name)

    def close(self):
        for process in self.workers:
            if process.poll() is None:
                process.kill()
                process.communicate()
