"""Reusable isolated runtime harness for self-contained BTHWANI journeys.

Each journey owns its own disposable PostgreSQL (tmpfs by default), Kratos,
loopback API process, and synthetic identities. No journey shares mutable
Python globals or relies on execution order from another suite.
"""

from __future__ import annotations

from dataclasses import dataclass
import json
import os
import pathlib
import re
import secrets
import select
import socket
import subprocess as sp
import tempfile
import time
import urllib.error
import urllib.request

POSTGRES_IMAGE = "postgres@sha256:64c8b0d31e4ab6ea665e8426ea406a94bf52de3c05b3a4a8bf713704eefa9328"
KRATOS_IMAGE = "oryd/kratos@sha256:2a13bb8d362c7a7ae33bd7c0f5168aee46921f15c916a06346db91c06dc76643"


def redact_diagnostic(text: str) -> str:
    """Strip long hex secrets and PostgreSQL DSNs from command diagnostics."""
    safe = re.sub(r"[0-9a-f]{24,}", "[redacted]", text)
    return re.sub(r"postgres(?:ql)?://[^\s\"']+", "[dsn redacted]", safe)


def free_loopback_port() -> int:
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return int(sock.getsockname()[1])


def token_headers(session_token: str) -> dict[str, str]:
    return {"X-Session-Token": session_token}


@dataclass(frozen=True)
class SyntheticIdentity:
    subject: str
    token: str
    email: str
    password: str

    @property
    def headers(self) -> dict[str, str]:
        return token_headers(self.token)


class RuntimeHarness:
    """Context manager managing one isolated synthetic BTHWANI stack."""

    def __init__(
        self,
        worktree: pathlib.Path,
        *,
        tmpfs: bool = True,
        migration_target: tuple[str, ...] = (),
        pg_stat_statements: bool = False,
    ) -> None:
        self.worktree = pathlib.Path(worktree).resolve()
        self.tmpfs = tmpfs
        self.migration_target = migration_target
        self.pg_stat_statements = pg_stat_statements
        self.tag = "bthwani-journey-" + secrets.token_hex(5)
        self.db_name = self.tag + "-db"
        self.kratos_name = self.tag + "-kratos"
        self.network_name = self.tag + "-net"
        self.db_password = secrets.token_hex(24)
        self.runtime_password = secrets.token_hex(24)
        self.owned_containers: list[str] = []
        self.network_created = False
        self.api_proc: sp.Popen[str] | None = None
        self.checks = 0
        self.stage = "setup"
        self.db_port = 0
        self.kratos_port = 0
        self.api_port = 0
        self.kratos_url = ""
        self.url = ""
        self._kratos_tmpdir: tempfile.TemporaryDirectory[str] | None = None

    def __enter__(self) -> "RuntimeHarness":
        try:
            self.start()
            return self
        except BaseException:
            self.close()
            raise

    def __exit__(self, exc_type, exc, tb) -> None:
        self.close()

    def _run(self, *args: str, input_data: str | None = None, timeout: int = 60) -> str:
        result = sp.run(args, input=input_data, text=True, capture_output=True, timeout=timeout)
        if result.returncode:
            safe = redact_diagnostic(result.stderr)
            if safe.strip():
                print("DIAGNOSTIC", safe[-1500:], flush=True)
            raise RuntimeError(f"{self.stage}: {args[0]} exit {result.returncode}")
        return result.stdout.strip()

    def docker(self, *args: str) -> str:
        return self._run("docker", *args)

    def _launch(self, name: str, *args: str) -> None:
        # Create first so a failed start still leaves an owned cleanup target.
        container = self.docker("create", "--name", name, *args)
        self.owned_containers.append(container)
        self.docker("start", container)

    def _wait(self, predicate) -> None:
        for _ in range(180):
            try:
                if predicate():
                    return
            except Exception:
                pass
            time.sleep(0.25)
        raise RuntimeError(f"{self.stage}: readiness timeout")

    def sql(self, query: str, database: str = "stores") -> str:
        return self.docker(
            "exec", self.db_name, "psql", "-X", "-v", "ON_ERROR_STOP=1",
            "-U", "postgres", "-d", database, "-At", "-c", query,
        )

    def _http_call(
        self,
        base: str,
        path: str,
        method: str = "GET",
        body: object = None,
        headers: dict[str, str] | None = None,
        *,
        timeout: int = 5,
    ) -> tuple[int, object]:
        req_headers = {"Accept": "application/json", **(headers or {})}
        if body is not None:
            req_headers["Content-Type"] = "application/json"
        req = urllib.request.Request(
            base + path,
            data=None if body is None else json.dumps(body).encode(),
            headers=req_headers,
            method=method,
        )
        try:
            with urllib.request.urlopen(req, timeout=timeout) as res:
                return res.status, json.loads(res.read() or b"null")
        except urllib.error.HTTPError as err:
            return err.code, None

    def call(
        self,
        path: str,
        method: str = "GET",
        body: object = None,
        headers: dict[str, str] | None = None,
        *,
        timeout: int = 5,
    ) -> tuple[int, object]:
        return self._http_call(self.url, path, method, body, headers, timeout=timeout)

    def kratos_call(
        self,
        path: str,
        method: str = "GET",
        body: object = None,
        headers: dict[str, str] | None = None,
        *,
        timeout: int = 5,
    ) -> tuple[int, object]:
        return self._http_call(self.kratos_url, path, method, body, headers, timeout=timeout)

    def check(self, name: str, condition: bool) -> None:
        if not condition:
            raise AssertionError(name)
        self.checks += 1
        print("PASS", name, flush=True)

    def register_identity(self, index: int) -> SyntheticIdentity:
        email = f"probe-{index}-{secrets.token_hex(5)}@example.invalid"
        password = secrets.token_urlsafe(30)
        status, flow = self.kratos_call("/self-service/registration/api")
        assert status == 200 and isinstance(flow, dict)
        status, result = self.kratos_call(
            "/self-service/registration?flow=" + flow["id"],
            "POST",
            {"method": "password", "password": password, "traits": {"email": email}},
            timeout=20,
        )
        assert status in (200, 201) and isinstance(result, dict) and result["session_token"], (
            f"synthetic registration returned HTTP {status}"
        )
        return SyntheticIdentity(
            subject=result["identity"]["id"],
            token=result["session_token"],
            email=email,
            password=password,
        )

    def _start_api(self, binary: pathlib.Path) -> sp.Popen[str]:
        web_root = self.worktree / "apps/merchant/dist"
        env = {
            **os.environ,
            "BTHWANI_API_SYNTHETIC_LOCAL": "1",
            "BTHWANI_API_RUNTIME_DSN": (
                f"postgres://scope_runtime:{self.runtime_password}"
                f"@127.0.0.1:{self.db_port}/stores?sslmode=disable"
            ),
            "BTHWANI_API_IDENTITY_URL": self.kratos_url,
            "BTHWANI_API_LISTEN": f"127.0.0.1:{self.api_port}",
            "BTHWANI_API_BROWSER_ORIGIN": "",
            "BTHWANI_API_WEB_ROOT": str(web_root),
        }
        proc = sp.Popen([str(binary)], stdout=sp.PIPE, stderr=sp.DEVNULL, text=True, env=env)
        if not proc.stdout or not select.select([proc.stdout], [], [], 15)[0]:
            self._stop_api(proc)
            raise RuntimeError("API startup timeout")
        if os.read(proc.stdout.fileno(), 256) != (self.url + "\n").encode():
            self._stop_api(proc)
            raise RuntimeError("unexpected API startup address")
        return proc

    @staticmethod
    def _stop_api(process: sp.Popen[str] | None) -> None:
        if process is None or process.poll() is not None:
            return
        process.terminate()
        try:
            process.wait(timeout=7)
        except sp.TimeoutExpired:
            process.kill()
            process.wait(timeout=5)
            raise RuntimeError("API failed to drain")

    def start(self) -> None:
        backend = self.worktree / "backend"
        migrations = backend / "database/migrations"
        locked_migrate = os.environ["BTHWANI_LOCKED_MIGRATE"]

        self.stage = "network"
        self.docker("network", "create", self.network_name)
        self.network_created = True

        self.stage = "postgres"
        db_storage = ("--tmpfs", "/var/lib/postgresql:rw,size=256m") if self.tmpfs else ()
        stats_args = (
            ("postgres", "-c", "shared_preload_libraries=pg_stat_statements")
            if self.pg_stat_statements
            else ()
        )
        self._launch(
            self.db_name, "--network", self.network_name, "--network-alias", "db",
            *db_storage, "-p", "127.0.0.1::5432",
            "-e", "POSTGRES_PASSWORD=" + self.db_password,
            "-e", "POSTGRES_DB=kratos", POSTGRES_IMAGE, *stats_args,
        )
        self._wait(lambda: self.docker("exec", self.db_name, "pg_isready", "-h", "127.0.0.1", "-U", "postgres", "-d", "kratos"))
        self.db_port = int(self.docker("port", self.db_name, "5432/tcp").removeprefix("127.0.0.1:"))
        self.sql("CREATE DATABASE stores", "postgres")
        self.sql(f"CREATE ROLE scope_runtime LOGIN PASSWORD '{self.runtime_password}'", "postgres")

        self.stage = "locked goose"
        migrate_env = {
            **os.environ,
            "BTHWANI_MIGRATION_DSN": f"postgres://postgres:{self.db_password}@127.0.0.1:{self.db_port}/stores?sslmode=disable",
        }
        latest = max(int(p.name.split("_", 1)[0]) for p in migrations.glob("*.sql"))
        expected = self.migration_target[0] if self.migration_target else str(latest)
        res = sp.run([locked_migrate, str(migrations), "up", *self.migration_target], env=migrate_env, capture_output=True, text=True, timeout=100)
        version = self.sql("SELECT max(version_id) FROM public.goose_db_version WHERE is_applied")
        self.check("runtime reaches requested migration", res.returncode == 0 and version == expected)

        self.stage = "kratos config"
        self._kratos_tmpdir = tempfile.TemporaryDirectory(prefix="bthwani-identity-fixture-")
        tdir = pathlib.Path(self._kratos_tmpdir.name)
        tdir.chmod(0o755)
        self.kratos_port = free_loopback_port()
        self.api_port = free_loopback_port()
        self.kratos_url = f"http://127.0.0.1:{self.kratos_port}"
        self.url = f"http://127.0.0.1:{self.api_port}"
        cfg = json.loads((self.worktree / "infra/dev/identity/kratos.json").read_text())
        cfg.pop("dsn", None)
        cfg["secrets"] = {"cookie": [secrets.token_hex(16)], "cipher": [secrets.token_hex(16)]}
        cfg["selfservice"]["methods"]["password"]["config"] = {"haveibeenpwned_enabled": False}
        old_origin = cfg["serve"]["public"]["base_url"].rstrip("/")
        cfg = json.loads(json.dumps(cfg).replace(old_origin, self.url))
        kratos_cfg = tdir / "kratos.json"
        schema_cfg = tdir / "identity.schema.json"
        kratos_cfg.write_text(json.dumps(cfg))
        schema_cfg.write_bytes((self.worktree / "infra/dev/identity/identity.schema.json").read_bytes())
        kratos_cfg.chmod(0o644)
        schema_cfg.chmod(0o644)
        kratos_dsn = f"postgres://postgres:{self.db_password}@db:5432/kratos?sslmode=disable"

        self.stage = "kratos migrate"
        self.docker("run", "--rm", "--network", self.network_name, "-e", f"DSN={kratos_dsn}", "-v", f"{tdir}:/probe:ro", KRATOS_IMAGE, "migrate", "sql", "-e", "--yes", "--config", "/probe/kratos.json")
        self.stage = "kratos serve"
        self._launch(
            self.kratos_name, "--network", self.network_name, "--network-alias", "kratos",
            "-e", f"DSN={kratos_dsn}",
            "-v", f"{tdir}:/probe:ro", "-p", f"127.0.0.1:{self.kratos_port}:4433",
            KRATOS_IMAGE, "serve", "--dev", "--config", "/probe/kratos.json",
        )
        self._wait(lambda: self.kratos_call("/health/ready")[0] == 200)
        self.check("public loopback only; admin unpublished", self.docker("port", self.kratos_name) == f"4433/tcp -> 127.0.0.1:{self.kratos_port}")

        self.stage = "backend"
        self.api_proc = self._start_api(backend / "bthwani-api")

    def close(self) -> None:
        errors: list[str] = []
        try:
            self._stop_api(self.api_proc)
            self.api_proc = None
        except Exception as err:
            errors.append(str(err))
        volumes_removed = 0
        for container in reversed(self.owned_containers):
            try:
                raw = sp.run(
                    ["docker", "inspect", "--format", "{{range .Mounts}}{{if eq .Type \"volume\"}}{{.Name}}\n{{end}}{{end}}", container],
                    text=True, capture_output=True, timeout=15,
                )
                vols = [v.strip() for v in raw.stdout.splitlines() if v.strip()]
                sp.run(["docker", "rm", "-f", container], capture_output=True, timeout=30)
                for vol in vols:
                    sp.run(["docker", "volume", "rm", "-f", vol], capture_output=True, timeout=15)
                    volumes_removed += 1
            except Exception as err:
                errors.append(str(err))
        self.owned_containers.clear()
        if self.network_created:
            sp.run(["docker", "network", "rm", self.network_name], capture_output=True, timeout=15)
            self.network_created = False
        if self._kratos_tmpdir is not None:
            self._kratos_tmpdir.cleanup()
            self._kratos_tmpdir = None
        print(f"Owned anonymous volumes removed {volumes_removed}", flush=True)
        if errors:
            raise RuntimeError("cleanup errors: " + "; ".join(errors))
        print("CLEANUP verified", flush=True)
