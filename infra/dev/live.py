"""Persistent, loopback-only synthetic Expo development on Linux."""
import argparse
import base64
import fcntl
import hashlib
import json
import os
import re
from pathlib import Path
import secrets
import shutil
import socket
import subprocess as sp
import sys
import time
import tempfile
import urllib.error
import urllib.request
from uuid import UUID, uuid5, NAMESPACE_URL

from build import install_fingerprint
from build_artifacts import artifact_identity, build_if_changed
from docker_tests import reap as reap_docker_tests
from live_api import APIPaths, current_build_error
from sql_sources import check_schema, check_schema_state, refresh_schema_manifest, schema_status
from lifecycle import (
    check_local_isolation_env,
    database_start_command,
    owned_failed_unit,
    service_start_action,
    stop_compose,
    wait_database_ready,
)
from synthetic_accounts import provision_accounts
from demo_media import with_demo_media_assets

root = Path.cwd()
base_state = Path.home() / ".local/state/bthwani" / hashlib.sha256(bytes(root)).hexdigest()[:12]
origin = "http://127.0.0.1:60279"
identity_port = 60281
api_port = 60282
identity = f"http://127.0.0.1:{identity_port}"
api = f"http://127.0.0.1:{api_port}"
gateway_port = 60279
apps = {
    "customer": {"ui_port": 61100, "host": f"customer.localhost:{gateway_port}",
                 "aliases": [f"127.0.0.1:{gateway_port}"], "mode": "metro", "ready_path": "/status"},
    "merchant": {"ui_port": 61101, "host": f"merchant.localhost:{gateway_port}",
                 "aliases": [], "mode": "metro", "ready_path": "/status"},
    "captain": {"ui_port": 61102, "host": f"captain.localhost:{gateway_port}",
                "aliases": [], "mode": "metro", "ready_path": "/status"},
    "operator": {"ui_port": 61103, "host": f"operator.localhost:{gateway_port}",
                 "aliases": [], "mode": "vite", "ready_path": "/"},
}
operator_maps_preview = os.environ.get("BTHWANI_OPERATOR_MAPS_PREVIEW") == "1"
if operator_maps_preview:
    apps["operator"]["aliases"] = ["localhost:13000", "127.0.0.1:13000"]
roles = tuple(apps)
services = {"payments": (60283, "/health", 200), "api": (60282, "/stores", 401),
            **{role: (app["ui_port"], app["ready_path"], 200) for role, app in apps.items()},
            "gateway": (gateway_port, "/stores", 401)}
env = os.environ
http = urllib.request.build_opener(urllib.request.ProxyHandler({}))


def run(*args, **kwargs):
    return sp.run(args, check=True, **kwargs)


def write_if_changed(path, content):
    data = content.encode()
    if not path.exists() or path.read_bytes() != data:
        path.write_bytes(data)


def config():
    inbox_token = state / "mail-sink-token"
    if not inbox_token.exists():
        fd = os.open(inbox_token, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        with os.fdopen(fd, "w") as f:
            f.write(secrets.token_hex(32) + "\n")
    if inbox_token.stat().st_mode & 0o777 != 0o600:
        inbox_token.chmod(0o600)
    payment_tokens = state / "synthetic-payment-tokens.json"
    if not payment_tokens.exists():
        fd = os.open(payment_tokens, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        with os.fdopen(fd, "w") as f:
            json.dump({"read": secrets.token_hex(32), "admin": secrets.token_hex(32), "payout": secrets.token_hex(32)}, f)
    payment_tokens.chmod(0o600)
    tokens = json.loads(payment_tokens.read_text())
    if "payout" not in tokens:
        tokens["payout"] = secrets.token_hex(32)
        fd, tmp = tempfile.mkstemp(prefix=".payment-tokens-", dir=state)
        try:
            with os.fdopen(fd, "w") as f:
                json.dump(tokens, f)
                f.flush()
                os.fsync(f.fileno())
            os.replace(tmp, payment_tokens)
        finally:
            if os.path.exists(tmp):
                os.unlink(tmp)
    path = state / "local.json"
    if not path.exists():
        with path.open("x") as f:
            json.dump({k: secrets.token_hex(16) for k in
                       ["admin", "runtime", "kratos", "cookie", "cipher", "password"]}, f)
    keys = json.loads(path.read_text())
    diagnostic_password = state / "postgres-diagnostics-password"
    if not diagnostic_password.exists():
        fd = os.open(diagnostic_password, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        with os.fdopen(fd, "w") as f:
            f.write(secrets.token_hex(24))
    diagnostic_password.chmod(0o600)
    keys["diagnostics"] = diagnostic_password.read_text().strip()
    if not re.fullmatch(r"[0-9a-f]{48}", keys["diagnostics"]):
        raise SystemExit("Invalid local PostgreSQL diagnostics password")
    write_if_changed(state / "password", keys["admin"])
    write_if_changed(state / "init.sql",
        f"CREATE ROLE scope_runtime LOGIN PASSWORD '{keys['runtime']}';\n"
        f"CREATE ROLE identity_runtime LOGIN PASSWORD '{keys['kratos']}';\n"
        "CREATE DATABASE kratos OWNER identity_runtime;\n"
        "REVOKE CONNECT ON DATABASE stores FROM PUBLIC;\n"
        "GRANT CONNECT ON DATABASE stores TO scope_runtime;\n"
        "REVOKE CONNECT ON DATABASE kratos FROM PUBLIC;\n"
        "GRANT CONNECT ON DATABASE kratos TO identity_runtime;\n")
    cfg = json.loads(Path("infra/dev/identity/kratos.json").read_text())
    if cfg["serve"]["public"]["base_url"] != origin + "/":
        raise SystemExit("Unexpected public identity origin")
    cfg["dsn"] = f"postgres://identity_runtime:{keys['kratos']}@db:5432/kratos?sslmode=disable"
    cfg["secrets"] = {k: [keys[k]] for k in ["cookie", "cipher"]}
    folder = state / "identity"
    folder.mkdir(exist_ok=True)
    folder.chmod(0o755)
    write_if_changed(folder / "kratos.json", json.dumps(cfg))
    write_if_changed(folder / "identity.schema.json",
                     Path("infra/dev/identity/identity.schema.json").read_text())
    # Container users need read access inside their individual mounts.
    # The enclosing state directory stays private to the host user.
    for file in [state / "password", state / "init.sql", *folder.iterdir()]:
        if file.stat().st_mode & 0o777 != 0o644:
            file.chmod(0o644)
    return keys


def ready(port, path, expected, host=None):
    req = urllib.request.Request(f"http://127.0.0.1:{port}{path}", headers={"Host": host} if host else {})
    try:
        with http.open(req, timeout=2) as response:
            return response.status == expected
    except urllib.error.HTTPError as e:
        return e.code == expected
    except OSError:
        return False


def wait(port, path, expected, host=None):
    for _ in range(90):
        if ready(port, path, expected, host=host):
            return
        time.sleep(.5)
    target = f"{host}{path}" if host else f"Port {port}"
    raise SystemExit(f"{target} failed readiness. Inspect ./dev live status and logs.")


def unit(name):
    if name not in services and name not in ("android-bridge", "browser"):
        raise ValueError("unknown development service")
    if not re.fullmatch(r"bthwani-live-[0-9a-f]{12}(?:-[a-z][a-z0-9-]{0,23})?", project):
        raise ValueError("invalid development project")
    return project + "-" + name + ".service"


def open_apps(selected_roles):
    """Open selected Web apps in one persistent browser and sign in normally."""
    if not selected_roles:
        return
    if not (env.get("DISPLAY") or env.get("WAYLAND_DISPLAY")):
        print("Web apps are ready at the listed URLs and will sign in with local synthetic accounts when opened.")
        print("Browser window not opened because this session has no graphical desktop.")
        return
    browser_module = root / ".git/bthwani-browser-tools/node_modules/playwright-core"
    node = env.get("BTHWANI_NODE")
    if not node or not browser_module.is_dir() or not Path("/usr/bin/google-chrome").is_file():
        print("Browser not opened: the local Chrome automation toolchain is unavailable.")
        return

    marker = state / "browser-roles"
    previous = marker.read_text().split() if marker.exists() else []
    desired = list(dict.fromkeys([*previous, *selected_roles])) if active("browser") else list(selected_roles)
    if active("browser") and desired == previous:
        print("Browser already open with the selected local apps.")
        return
    if active("browser"):
        run("systemctl", "--user", "stop", unit("browser"))
    ready_file = state / "browser-ready.json"
    ready_file.unlink(missing_ok=True)
    browser_profile = state / "browser-profile"
    browser_profile.mkdir(mode=0o700, exist_ok=True)
    browser_profile.chmod(0o700)
    marker.write_text(" ".join(desired) + "\n")
    marker.chmod(0o600)
    command = [node, root / "infra/dev/open-local-apps.cjs", str(state),
               str(browser_profile), ",".join(desired), str(browser_module)]
    args = ["systemd-run", "--user", "--collect", "--unit", unit("browser"),
            "--working-directory", root]
    for key in ("DISPLAY", "WAYLAND_DISPLAY", "XAUTHORITY", "DBUS_SESSION_BUS_ADDRESS", "XDG_RUNTIME_DIR"):
        if env.get(key):
            args.extend(("--setenv=" + key + "=" + env[key],))
    try:
        run(*args, *command)
    except (OSError, sp.CalledProcessError):
        print("Browser launch failed, but the local apps are ready. Check the browser service journal.")
        return
    for _ in range(120):
        if ready_file.exists():
            try:
                result = json.loads(ready_file.read_text())
            except (OSError, json.JSONDecodeError):
                result = {}
            if result.get("ready"):
                for role in desired:
                    print(f"Browser {role.title()}: {'signed in' if result.get('roles', {}).get(role) else 'opened; sign-in needs attention'}")
                return
        if not active("browser"):
            break
        time.sleep(.25)
    print("Browser launch did not finish. Check the local browser service journal.")


def start_android_bridge():
    if active("android-bridge"):
        return
    release_failed_unit("android-bridge")
    ports = [app["ui_port"] for app in apps.values() if app["mode"] == "metro"] + [api_port, identity_port]
    run("systemd-run", "--user", "--collect", "--unit", unit("android-bridge"),
        "--working-directory", root, "-p", "Restart=on-failure", "-p", "RestartSec=2",
        sys.executable, "-B", root / "infra/dev/android.py", "--watch", *map(str, ports))


def active(name):
    return sp.run(["systemctl", "--user", "is-active", "--quiet", unit(name)]).returncode == 0


def release_failed_unit(name):
    service = unit(name)
    args = ("systemctl", "--user")
    if sp.run([*args, "is-failed", "--quiet", service]).returncode != 0:
        return

    def properties():
        output = sp.run([*args, "show", service, "-p", "LoadState", "-p", "ActiveState",
                         "-p", "Transient", "-p", "FragmentPath"], capture_output=True, text=True)
        return dict(line.split("=", 1) for line in output.stdout.splitlines() if "=" in line)

    current = properties()
    if current.get("LoadState") == "not-found":
        return
    runtime_dir = Path("/run/user") / str(os.getuid())
    if not owned_failed_unit(service, current, runtime_dir):
        raise SystemExit(f"Refusing to reset non-owned or non-failed unit {service}.")
    # Old transient units may collect only when inactive, not when failed.
    run(*args, "reset-failed", service)
    for _ in range(30):
        if properties().get("LoadState") == "not-found":
            return
        time.sleep(.1)
    raise SystemExit(f"Failed unit {service} is still loaded after reset.")


def start(name, cwd, command, extra, wait_ready=True):
    settings = state / (name + ".env")
    environment = "".join(f"{key}={value}\n" for key, value in extra.items())
    if active(name) and (not settings.exists() or settings.read_text() != environment):
        # A transient unit does not reread its EnvironmentFile. Restart when
        # local configuration changes so Metro receives the current dev role.
        run("systemctl", "--user", "stop", unit(name))
    action = service_start_action(active(name), ready(*services[name]))
    if action == "restart":
        # An owned supervisor can remain active after its child failed to build.
        # Once schema and dependency preflights have passed, replace that stale
        # process instead of reporting a misleading readiness timeout.
        run("systemctl", "--user", "stop", unit(name))
    launched = False
    if action != "reuse":
        port = services[name][0]
        try:
            with socket.socket() as sock:
                sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
                sock.bind(("127.0.0.1", port))
        except OSError:
            raise SystemExit(f"Port {port} became unavailable before starting {name}.") from None
        release_failed_unit(name)
        settings.write_text(environment)
        settings.chmod(0o600)
        run("systemd-run", "--user", "--collect", "--unit", unit(name),
            "--working-directory", cwd, "-p", "EnvironmentFile=" + str(settings),
            "-p", "TimeoutStopSec=10", *command)
        launched = True
    if wait_ready:
        try:
            wait(*services[name])
        except BaseException:
            if launched and active(name):
                sp.run(["systemctl", "--user", "stop", unit(name)], check=False)
            raise
    return launched


def register(email, password):
    def flow(kind):
        url = identity + "/self-service/" + kind
        with http.open(url + "/api", timeout=5) as response:
            flow_id = json.load(response)["id"]
        body = {"method": "password", "password": password}
        if kind == "registration":
            body["traits"] = {"email": email}
        else:
            body["identifier"] = email
        request = urllib.request.Request(url + "?flow=" + flow_id, json.dumps(body).encode(),
                                         {"Content-Type": "application/json", "Accept": "application/json"})
        with http.open(request, timeout=10) as response:
            data = json.load(response)
        return UUID(data["session"]["identity"]["id"])
    try:
        return flow("registration")
    except urllib.error.HTTPError as e:
        if e.code != 400:
            raise
        return flow("login")


def execute_seed_sql(sql):
    run(*compose, "exec", "-T", "db", "psql", "-X", "-q", "-v", "ON_ERROR_STOP=1",
        "-U", "postgres", "-d", "stores", input=sql, text=True)


def delivery_demo(participants):
    sql = Path("infra/dev/demo/delivery.sql").read_text()
    for role, subject in participants.items():
        sql = sql.replace("@" + role, str(subject))
    execute_seed_sql(sql)


def wallet_demo(admin_token, reviewer_subject):
    path = state / "wallet-customer.txt"
    if not path.exists():
        with path.open("x") as f:
            f.write(f"wallet-customer-{state.name}@example.invalid\n{secrets.token_hex(16)}\n")
    subject = register(*path.read_text().splitlines())
    sql = f"""BEGIN;
    DO $$ BEGIN
      IF EXISTS (SELECT FROM identity.people WHERE id=7201)
         AND NOT EXISTS (SELECT FROM identity.identity_links WHERE provider_subject='{subject}' AND person_id=7201)
      THEN RAISE EXCEPTION 'Conflicting wallet demo person'; END IF;
    END $$;
    INSERT INTO identity.people VALUES (7201) ON CONFLICT DO NOTHING;
    INSERT INTO identity.identity_links VALUES ('{subject}',7201) ON CONFLICT DO NOTHING;
    INSERT INTO finance.synthetic_wallet_bindings(provider,wallet_ref,role,person_id,merchant_id) VALUES
      ('synthetic-a','72010000-0000-4000-8000-000000000001','customer',7201,NULL),
      ('synthetic-b','72010000-0000-4000-8000-000000000002','customer',7201,NULL) ON CONFLICT DO NOTHING;
    DO $$ BEGIN
      IF NOT EXISTS (SELECT FROM identity.identity_links WHERE provider_subject='{subject}' AND person_id=7201)
      OR NOT EXISTS (SELECT FROM finance.synthetic_wallet_bindings WHERE provider='synthetic-a'
        AND wallet_ref='72010000-0000-4000-8000-000000000001' AND role='customer' AND person_id=7201)
      OR NOT EXISTS (SELECT FROM finance.synthetic_wallet_bindings WHERE provider='synthetic-b'
        AND wallet_ref='72010000-0000-4000-8000-000000000002' AND role='customer' AND person_id=7201)
      THEN RAISE EXCEPTION 'Conflicting wallet demo owner'; END IF;
    END $$;
    DO $$ BEGIN
      IF NOT EXISTS (SELECT FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
        WHERE l.provider_subject='{reviewer_subject}' AND o.person_id=5 AND o.state='active')
      THEN RAISE EXCEPTION 'Conflicting wallet demo reviewer'; END IF;
    END $$;
    INSERT INTO finance.synthetic_wallet_reviewers(person_id) VALUES (5) ON CONFLICT DO NOTHING;
    DO $$ BEGIN
      IF NOT EXISTS (SELECT FROM finance.synthetic_wallet_reviewers WHERE person_id=5 AND enabled)
      THEN RAISE EXCEPTION 'Wallet demo reviewer is disabled'; END IF;
    END $$;
    COMMIT;"""
    execute_seed_sql(sql)
    for number, provider, status in ((1, "synthetic-a", "confirmed"), (2, "synthetic-b", "pending")):
        transfer = {"provider": provider, "reference": f"72010000-0000-4000-8000-{number:012d}",
                    "walletReference": f"72010000-0000-4000-8000-{number:012d}",
                    "status": status, "currency": "YER", "grossMinor": 250, "feeMinor": 5, "netMinor": 245}
        request = urllib.request.Request("http://127.0.0.1:60283/admin/transfers",
            json.dumps(transfer).encode(), {"Content-Type": "application/json", "Authorization": "Bearer " + admin_token})
        with http.open(request, timeout=5) as response:
            if response.status != 200:
                raise RuntimeError("Synthetic wallet demo seed failed")
    # Only the two documented synthetic candidate wallets receive demo proof.
    # Re-running the demo after a request seeds the provider's original proof.
    proof_query = """SELECT coalesce(jsonb_agg(jsonb_build_object(
      'requestId',r.request_id,'provider',r.provider,'walletReference',r.wallet_ref,
      'ownerSubject',r.subject,'expiresAt',r.created_at+interval '10 minutes')), '[]'::jsonb)
      FROM finance.synthetic_wallet_change_requests r
      WHERE r.person_id=7201 AND
        ((r.provider='synthetic-a' AND r.wallet_ref='72010000-0000-4000-8000-000000000003')
         OR (r.provider='synthetic-b' AND r.wallet_ref='72010000-0000-4000-8000-000000000004'))
        AND NOT EXISTS (SELECT FROM finance.synthetic_wallet_change_decisions d
          WHERE d.request_id=r.request_id)"""
    raw = sp.check_output([*compose, "exec", "-T", "db", "psql", "-XAt", "-v", "ON_ERROR_STOP=1",
                           "-U", "postgres", "-d", "stores", "-c", proof_query], text=True)
    for proof in json.loads(raw):
        proof["proofId"] = str(uuid5(NAMESPACE_URL, "bthwani:synthetic-wallet-proof:" + proof["requestId"]))
        proof["status"] = "verified"
        request = urllib.request.Request("http://127.0.0.1:60283/admin/ownership",
            json.dumps(proof).encode(), {"Content-Type": "application/json", "Authorization": "Bearer " + admin_token})
        with http.open(request, timeout=5) as response:
            if response.status != 200:
                raise RuntimeError("Synthetic ownership proof seed failed")
    print("Synthetic candidate wallets: 72010000-0000-4000-8000-000000000003 (A), 72010000-0000-4000-8000-000000000004 (B)")
    print("Synthetic wallet Customer login:", path)
    print("Synthetic transfer references: 72010000-0000-4000-8000-000000000001 (A), 72010000-0000-4000-8000-000000000002 (B)")


def check_profile_ports():
    # Profiles isolate state, not ports. Fail before migrations if another
    # environment owns any of the shared loopback listeners.
    running = set(sp.check_output([*compose, "ps", "--status", "running", "--services"],
                                  text=True).splitlines())
    ports = {60280: bool({"db", "local-bridge"} & running),
             60281: bool({"identity", "local-bridge"} & running),
             60282: active("api"), 60283: active("payments"), gateway_port: active("gateway")}
    ports.update({app["ui_port"]: active(role) for role, app in apps.items()})
    for port, owned in ports.items():
        if not owned:
            try:
                with socket.socket() as sock:
                    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
                    sock.bind(("127.0.0.1", port))
            except OSError:
                raise SystemExit(f"Port {port} is in use outside profile {profile}; stop its owning environment first.") from None


def all_browser_origins():
    origins = []
    for app in apps.values():
        origins.append("http://" + app["host"])
        for alias in app["aliases"]:
            origins.append("http://" + alias)
    return ",".join(origins)


def gateway_routes():
    return [
        {"hosts": [app["host"], *app["aliases"]],
         "ui": f"http://127.0.0.1:{app['ui_port']}",
         "mode": app["mode"]}
        for app in apps.values()
    ]


def ensure_shared(selected_roles):
    cache = Path(env["BTHWANI_CACHE"])
    common = dict(PATH=str(Path(env["BTHWANI_NODE"]).parent) + ":" +
                  str(Path(env["BTHWANI_GO"]).parent) + ":" + env["PATH"],
                  GOMODCACHE=str(cache / "gomod"), GOCACHE=str(cache / "gobuild"),
                  GOPROXY="off", GOTOOLCHAIN="local", LIVE_STATE=str(state))
    env.update(common)
    manifest = root / "backend/database/migrations.sha256"
    if refresh_schema_manifest(root / "backend", manifest):
        print("Refreshed local migration checksums from SQL sources.", flush=True)
    schema = check_schema(root / "backend", manifest)
    applied = state / "applied"
    if applied.exists() and not schema.startswith(applied.read_bytes()):
        raise SystemExit(f"Applied migration history changed. Run ./dev live reset --profile {profile}, then retry ./dev live up.")
    if active("api"):
        if not applied.exists() or schema != applied.read_bytes():
            # The old API cannot serve safely across a schema migration.
            run("systemctl", "--user", "stop", unit("api"))
        elif current_build_error(root / "backend", applied):
            # Keep the last working API available if the replacement cannot build.
            try:
                run(sys.executable, "-B", root / "infra/dev/live_api.py", "validate",
                    cwd=root / "backend", env=env)
            except sp.CalledProcessError:
                raise SystemExit("API replacement failed validation. The previous API is still running. "
                                 "Inspect the build output and retry ./dev live up.") from None
            if current_build_error(root / "backend", applied):
                run("systemctl", "--user", "stop", unit("api"))
    fingerprint = install_fingerprint(root)
    installed = state / "installed"
    missing_bins = [role for role in selected_roles
                    if not (root / "apps" / role / "node_modules/.bin" / ("vite" if role == "operator" else "expo")).is_file()]
    if not installed.exists() or installed.read_bytes() != fingerprint or missing_bins:
        for role in selected_roles:
            if active(role):
                run("systemctl", "--user", "stop", unit(role))
        # pnpm's policy checks also need registry metadata, which may be absent
        # even when package tarballs are cached. Fetch cache misses when needed.
        run(env["BTHWANI_PNPM"], "install", "--prefer-offline", "--frozen-lockfile",
            "--ignore-scripts", "--strict-peer-dependencies", "--store-dir", cache / "pnpm-store",
            env={**env, "XDG_CACHE_HOME": str(cache / "npm-cache"),
                 "XDG_DATA_HOME": str(cache / "npm-data")}, stdin=sp.DEVNULL)
        installed.write_bytes(fingerprint)
    keys = config()
    def migrate_sources():
        directory = root / "tools/locked-migrate"
        return [directory / "go.mod", directory / "go.sum", *directory.glob("*.go")]
    build_if_changed(state, "migrate", migrate_sources,
                     ["go", "build", "-mod=readonly", "-o", "{output}", "."],
                     cwd="tools/locked-migrate")
    build_if_changed(state, "gateway", [root / "infra/dev/gateway/main.go"],
                     ["go", "build", "-o", "{output}", "infra/dev/gateway/main.go"])
    build_if_changed(state, "mail-sink", [root / "infra/dev/identity/mail-sink.go"],
                     ["env", "CGO_ENABLED=0", "go", "build", "-o", "{output}",
                      "infra/dev/identity/mail-sink.go"])
    build_if_changed(
        state, "local-bridge", [root / "infra/dev/local-bridge/main.go"],
        ["env", "CGO_ENABLED=0", "go", "build", "-o", "{output}",
         "infra/dev/local-bridge/main.go"])
    def payment_sources():
        return [root / "backend/go.mod", root / "backend/go.sum",
                *(p for p in (root / "backend/cmd/synthetic-payment-provider").glob("*.go")
                  if not p.name.endswith("_test.go"))]

    build_if_changed(state, "synthetic-payment-provider", payment_sources,
                     ["go", "build", "-mod=readonly", "-o", "{output}",
                      "./cmd/synthetic-payment-provider"], cwd=root / "backend")
    # Reconcile network changes while retaining the existing database volume.
    try:
        run(*database_start_command(compose))
    except sp.CalledProcessError:
        raise SystemExit(
            "Local PostgreSQL did not become healthy. Its data volume was preserved. "
            "Inspect the Compose db logs and retry ./dev live up."
        ) from None
    if not wait_database_ready(compose):
        raise SystemExit(
            "Local PostgreSQL is still unavailable. Its data volume was preserved. "
            "Inspect the Compose db logs and retry ./dev live up."
        )
    # Release the old identity port when upgrading from direct publication.
    run(*compose, "up", "--no-start", "--no-deps", "--pull", "never", "identity")
    bridge_version = artifact_identity(state / "local-bridge")
    bridge_record = state / "local-bridge.running"
    bridge_options = ["--force-recreate"] if not bridge_record.exists() or bridge_record.read_bytes() != bridge_version else []
    run(*compose, "up", "-d", "--wait", "--wait-timeout", "300", "--no-deps",
        "--pull", "never", *bridge_options, "local-bridge")
    bridge_record.write_bytes(bridge_version)
    dsn = "postgres://{}:{}@127.0.0.1:60280/stores?sslmode=disable"
    if not applied.exists() or applied.read_bytes() != schema:
        with tempfile.TemporaryDirectory(dir=state) as tmp:
            snapshot = Path(tmp) / "database/migrations"
            shutil.copytree(root / "backend/database/migrations", snapshot)
            if check_schema(Path(tmp), manifest) != schema:
                raise SystemExit("Migration inputs changed during startup")
            run(state / "migrate", snapshot, "up",
                env={**env, "BTHWANI_MIGRATION_DSN": dsn.format("postgres", keys["admin"])})
            recorded = Path(tmp) / "applied"
            recorded.write_bytes(schema)
            recorded.replace(applied)
    if check_schema(root / "backend", manifest) != schema:
        raise SystemExit("Schema changed during migration. Verify the new inputs and run up again.")
    # Local-only extension and a role limited to the redacted projection.
    diagnostic_password = keys["diagnostics"]
    execute_seed_sql(f"""
      CREATE EXTENSION IF NOT EXISTS pg_stat_statements WITH SCHEMA public;
      DO $role$ BEGIN
       IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname='platform_diagnostics') THEN
        CREATE ROLE platform_diagnostics LOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS
         PASSWORD '{diagnostic_password}';
       END IF;
      END $role$;
      ALTER ROLE platform_diagnostics PASSWORD '{diagnostic_password}';
      ALTER ROLE platform_diagnostics SET default_transaction_read_only=on;
      GRANT CONNECT ON DATABASE stores TO platform_diagnostics;
      GRANT USAGE ON SCHEMA platform TO platform_diagnostics;
      GRANT EXECUTE ON FUNCTION platform.postgres_diagnostics() TO platform_diagnostics;
      GRANT EXECUTE ON FUNCTION platform.webhook_queue_diagnostics() TO platform_diagnostics;
    """)
    identity_version = hashlib.sha256(
        (state / "identity/kratos.json").read_bytes() +
        (state / "identity/identity.schema.json").read_bytes() +
        (root / "infra/dev/compose.yaml").read_bytes() +
        (state / "mail-sink-token").read_bytes() +
        artifact_identity(state / "mail-sink")).digest()
    identity_record = state / "identity.running"
    identity_changed = not identity_record.exists() or identity_record.read_bytes() != identity_version
    if identity_changed:
        # A bind mount retains the old inode when the executable is replaced.
        run(*compose, "up", "-d", "--pull", "never", "--no-deps",
            "--force-recreate", "mail-sink")
    if not ready(60281, "/health/ready", 200):
        run(*compose, "run", "--rm", "--pull", "never", "identity", "migrate",
            "sql", "up", "-e", "--yes", "--config", "/probe/kratos.json", stdout=sp.DEVNULL)
        run(*compose, "up", "-d", "--pull", "never", "identity")
        wait(60281, "/health/ready", 200)
    else:
        if identity_changed:
            run(*compose, "up", "-d", "--pull", "never", "--no-deps",
                "--force-recreate", "identity")
            wait(60281, "/health/ready", 200)
        else:
            run(*compose, "up", "-d", "--pull", "never", "mail-sink")
    identity_record.write_bytes(identity_version)
    market_marker = state / "market.initialized"
    initialize_market = market_enabled and not market_marker.exists()
    account_roles = set(selected_roles)
    if args.developer_demo:
        account_roles.add("operator")
    if args.store_ownership_demo or args.lot_expiry_demo or args.unsafe_lot_demo or args.stock_advice_demo or args.private_image_demo or args.offer_alert_demo or args.comparison_demo or args.bilingual_demo or args.import_demo or args.readiness_demo or args.store_search_demo:
        account_roles.add("merchant")
    if args.loyalty_earning_demo or args.delivery_demo or args.shift_demo or args.tip_demo or args.fare_demo or args.custody_return_demo or args.reschedule_demo or args.cod_discrepancy_demo or args.delivery_tracking_demo or args.ride_tracking_demo or initialize_market:
        account_roles.update(("merchant", "customer", "captain"))
    if args.reservations_demo or (profile == "development" and not args.no_market):
        account_roles.update(("merchant", "customer", "operator"))
    if args.loyalty_earning_demo or initialize_market or args.store_ownership_demo or args.staff_policy_demo or args.shift_demo or args.tip_demo or args.fare_demo or args.custody_return_demo or args.reschedule_demo or args.cod_discrepancy_demo or args.delivery_tracking_demo or args.ride_tracking_demo:
        account_roles.add("operator")
    if args.wallet_demo or args.order_safety_demo or args.private_image_demo or args.offer_alert_demo or args.comparison_demo or args.bilingual_demo or args.import_demo or args.readiness_demo:
        account_roles.add("operator")
    if args.order_safety_demo:
        account_roles.update(("merchant", "customer"))
    if args.own_store_checkout_demo:
        account_roles.update(("merchant", "operator"))
    if args.checkout_choice_demo:
        account_roles.update(("merchant", "operator", "customer"))
    if args.captain_service_demo:
        account_roles.update(("captain", "merchant", "operator", "customer"))
    subjects = provision_accounts(account_roles, state, keys["password"], register, execute_seed_sql,
                                  service_scenarios=args.captain_service_demo)
    if "operator" in account_roles:
        execute_seed_sql(Path("infra/dev/demo/system-observability.sql").read_text())
    if args.loyalty_earning_demo or args.delivery_demo or args.shift_demo or args.tip_demo or args.fare_demo or args.custody_return_demo or args.reschedule_demo or args.cod_discrepancy_demo or args.delivery_tracking_demo or args.ride_tracking_demo or initialize_market:
        delivery_demo({role: subjects[role] for role in ("customer", "captain")})
    if args.shift_demo:
        execute_seed_sql(Path("infra/dev/demo/captain-shift.sql").read_text())
    if args.ride_tracking_demo:
        execute_seed_sql(Path("infra/dev/demo/passenger-tracking.sql").read_text())
    if args.fare_demo:
        execute_seed_sql(Path("infra/dev/demo/ride-offers.sql").read_text())
    if args.tip_demo:
        execute_seed_sql(Path("infra/dev/demo/captain-tip.sql").read_text())
        execute_seed_sql(Path("infra/dev/demo/ride-rating-appeal.sql").read_text())
    if initialize_market or args.staff_policy_demo:
        execute_seed_sql(Path("infra/dev/demo/staff-policy.sql").read_text())
    if initialize_market:
        market_sql = Path("infra/dev/demo/market.sql").read_text()
        execute_seed_sql(with_demo_media_assets(market_sql, root))
        execute_seed_sql(Path("infra/dev/demo/loyalty-programs.sql").read_text())
    if market_enabled:
        execute_seed_sql(Path("infra/dev/demo/shopping-sites.sql").read_text())
        banner_sql=Path("infra/dev/demo/discovery-offer-banners.sql").read_text()
        execute_seed_sql(with_demo_media_assets(banner_sql, root))
        execute_seed_sql(Path("infra/dev/demo/prize-wheel.sql").read_text())
        execute_seed_sql(Path("infra/dev/demo/delivery-subscriptions.sql").read_text())
        execute_seed_sql(Path("infra/dev/demo/delivery-funding.sql").read_text())
    if args.order_safety_demo:
        execute_seed_sql(Path("infra/dev/demo/order-safety.sql").read_text())
    if args.own_store_checkout_demo:
        execute_seed_sql(Path("infra/dev/demo/own-store-checkout.sql").read_text())
    if args.reschedule_demo:
        execute_seed_sql(Path("infra/dev/demo/delivery-reschedule.sql").read_text())
    if args.gift_credits_demo:
        execute_seed_sql(Path("infra/dev/demo/gift-credits.sql").read_text())
    if args.loyalty_earning_demo:
        execute_seed_sql(Path("infra/dev/demo/loyalty-earning.sql").read_text())
    if args.loyalty_budget_demo:
        execute_seed_sql(Path("infra/dev/demo/loyalty-budget.sql").read_text())
    if args.external_delivery_demo:
        execute_seed_sql(Path("infra/dev/demo/external-delivery.sql").read_text())
    if args.store_support_access_demo:
        execute_seed_sql(Path("infra/dev/demo/store-support-access.sql").read_text())
    if args.support_temp_access_demo:
        execute_seed_sql(Path("infra/dev/demo/support-temp-access.sql").read_text())
    if args.support_conversations_demo:
        execute_seed_sql(Path("infra/dev/demo/support-conversations.sql").read_text())
    if args.reservations_demo or (profile == "development" and not args.no_market):
        execute_seed_sql(Path("infra/dev/demo/reservations.sql").read_text())
        reservation_content = Path("infra/dev/demo/reservations-content.sql").read_text()
        execute_seed_sql(with_demo_media_assets(reservation_content, root))
    if args.developer_demo:
        key_path = state / "developer-webhook-key"
        if not key_path.exists():
            fd = os.open(key_path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
            with os.fdopen(fd, "w") as f:
                f.write(base64.b64encode(secrets.token_bytes(32)).decode())
        execute_seed_sql(Path("infra/dev/demo/developer.sql").read_text())
    if args.custody_return_demo:
        execute_seed_sql(Path("infra/dev/demo/custody-return.sql").read_text())
    if args.lot_expiry_demo:
        execute_seed_sql(Path("infra/dev/demo/lot-expiry.sql").read_text())
    if args.unsafe_lot_demo:
        execute_seed_sql(Path("infra/dev/demo/unsafe-lot.sql").read_text())
    if args.comparison_demo or args.bilingual_demo:
        execute_seed_sql(Path("infra/dev/demo/product-comparison.sql").read_text())
    if args.bilingual_demo:
        execute_seed_sql(Path("infra/dev/demo/bilingual-product.sql").read_text())
    if args.import_demo:
        execute_seed_sql(Path("infra/dev/demo/catalogue-import.sql").read_text())
    if args.readiness_demo:
        execute_seed_sql(Path("infra/dev/demo/store-intake-readiness.sql").read_text())
    if args.location_review_demo:
        execute_seed_sql(Path("infra/dev/demo/store-location-review.sql").read_text())
    if args.store_search_demo:
        execute_seed_sql(Path("infra/dev/demo/store-search-readiness.sql").read_text())
    if args.offer_alert_demo:
        execute_seed_sql(Path("infra/dev/demo/offer-alerts.sql").read_text())
    if args.private_image_demo:
        execute_seed_sql(Path("infra/dev/demo/private-product-image.sql").read_text())
    if args.stock_advice_demo:
        execute_seed_sql(Path("infra/dev/demo/stock-advice.sql").read_text())
    if args.store_ownership_demo:
        execute_seed_sql(Path("infra/dev/demo/store-ownership-transfer.sql").read_text())
    if args.cod_discrepancy_demo:
        execute_seed_sql(Path("infra/dev/demo/cod-discrepancy.sql").read_text())
    if args.merchant_agreement_demo:
        execute_seed_sql(Path("infra/dev/demo/merchant-agreement.sql").read_text())
    if initialize_market or args.checkout_choice_demo:
        execute_seed_sql(Path("infra/dev/demo/checkout-payment-choice.sql").read_text())
        execute_seed_sql(Path("infra/dev/demo/store-pickup-choice.sql").read_text())
        execute_seed_sql(Path("infra/dev/demo/captain-cod-coverage.sql").read_text())
    if args.delivery_tracking_demo:
        execute_seed_sql(Path("infra/dev/demo/delivery-tracking.sql").read_text())
    payment_tokens = json.loads((state / "synthetic-payment-tokens.json").read_text())
    payment_version = hashlib.sha256(artifact_identity(state / "synthetic-payment-provider") +
                                     (state / "synthetic-payment-tokens.json").read_bytes()).digest()
    payment_record = state / "payments.running"
    if active("payments") and (not payment_record.exists() or payment_record.read_bytes() != payment_version):
        run("systemctl", "--user", "stop", unit("payments"))
    start("payments", root, [state / "synthetic-payment-provider"],
          {"SYNTHETIC_LISTEN": "127.0.0.1:60283", "SYNTHETIC_READ_TOKEN": payment_tokens["read"],
           "SYNTHETIC_ADMIN_TOKEN": payment_tokens["admin"], "SYNTHETIC_PAYOUT_TOKEN": payment_tokens["payout"],
           "SYNTHETIC_PAYOUT_STATE": str(state / "synthetic-payouts.json")})
    payment_record.write_bytes(payment_version)
    if initialize_market or args.loyalty_earning_demo:
        # Register the seeded top-ups with the local provider as well as the ledger.
        raw = sp.check_output([*compose, "exec", "-T", "db", "psql", "-XqAt", "-v", "ON_ERROR_STOP=1",
            "-U", "postgres", "-d", "stores", "-c", """SELECT coalesce(jsonb_agg(jsonb_build_object(
              'provider',provider,'reference',transfer_ref,'walletReference',wallet_ref,'status',status,
              'currency',currency,'grossMinor',gross,'feeMinor',fee,'netMinor',net)), '[]'::jsonb)
              FROM finance.synthetic_topups WHERE person_id=7101 AND provider='synthetic-a'"""], text=True)
        for transfer in json.loads(raw):
            request = urllib.request.Request("http://127.0.0.1:60283/admin/transfers",
                json.dumps(transfer).encode(), {"Content-Type": "application/json",
                "Authorization": "Bearer " + payment_tokens["admin"]})
            with http.open(request, timeout=5) as response:
                if response.status != 200:
                    raise RuntimeError("Local market payment fixture failed")
    if initialize_market:
        market_marker.write_text("initialized\n")
    if args.wallet_demo:
        wallet_demo(payment_tokens["admin"], subjects["operator"])
    tools = {k: env["BTHWANI_" + k] for k in ("SQLC", "OAPI", "TS_OPENAPI")}
    browser_origins = all_browser_origins()
    api_config = state / "api.browser-origins"
    developer_key_path = state / "developer-webhook-key"
    developer_key = developer_key_path.read_text().strip() if developer_key_path.exists() else ""
    video_tool = env.get("BTHWANI_FFMPEG")
    local_video_tool = Path.home() / ".local/share/bthwani/toolchain/ffmpeg-6.1.1/bin/ffmpeg"
    if not video_tool and local_video_tool.is_file():
        video_tool = str(local_video_tool)
    api_version = hashlib.sha256(browser_origins.encode() + payment_tokens["read"].encode() +
                                 payment_tokens["payout"].encode() + (video_tool or "").encode() +
                                 developer_key.encode() + keys["diagnostics"].encode()).digest()
    if active("api") and (not api_config.exists() or api_config.read_bytes() != api_version):
        run("systemctl", "--user", "stop", unit("api"))
    api_paths = APIPaths(state)
    api_paths.root.mkdir(mode=0o700, parents=True, exist_ok=True)
    start("api", root / "backend", [env["BTHWANI_AIR"], "-c", ".air.toml", "-tmp_dir", str(api_paths.air)],
          {**common, **{"BTHWANI_" + k: v for k, v in tools.items()},
           **({"BTHWANI_FFMPEG": video_tool} if video_tool else {}),
           "BTHWANI_API_SYNTHETIC_LOCAL": "1", "BTHWANI_API_RUNTIME_DSN": dsn.format("scope_runtime", keys["runtime"]),
           "BTHWANI_API_DIAGNOSTICS_DSN": dsn.format("platform_diagnostics", keys["diagnostics"]),
           "BTHWANI_API_IDENTITY_URL": identity, "BTHWANI_API_LISTEN": "127.0.0.1:60282",
           "BTHWANI_API_BROWSER_ORIGINS": browser_origins,
           **({"BTHWANI_DEVELOPER_WEBHOOK_KEY": developer_key} if developer_key else {}),
           "BTHWANI_SYNTHETIC_PAYMENT_PROVIDER_URL": "http://127.0.0.1:60283",
           "BTHWANI_SYNTHETIC_PAYMENT_PROVIDER_TOKEN": payment_tokens["read"],
           "BTHWANI_SYNTHETIC_PAYMENT_PAYOUT_TOKEN": payment_tokens["payout"]})
    api_error = current_build_error(root / "backend", applied)
    if api_error:
        raise SystemExit(api_error)
    api_config.write_bytes(api_version)
    routes_json = json.dumps(gateway_routes(), separators=(",", ":"))
    gateway_version = hashlib.sha256(artifact_identity(state / "gateway") + routes_json.encode()).digest()
    running_version = state / "gateway.running"
    if active("gateway") and (not running_version.exists() or running_version.read_bytes() != gateway_version):
        run("systemctl", "--user", "stop", unit("gateway"))
    start("gateway", root, [state / "gateway"],
          {"DEV_LISTEN": f"127.0.0.1:{gateway_port}", "DEV_API": api,
           "DEV_REPO_ROOT": str(root), "DEV_ROUTES": routes_json,
           **({"DEV_OPERATOR_MAPS_LISTEN": "127.0.0.1:13000"} if operator_maps_preview else {})})
    running_version.write_bytes(gateway_version)
    return common


def up(selected_roles):
    # Check the interpreter used by the contract generator and UI shims before
    # changing services, dependencies or the persistent database.
    node = Path(env.get("BTHWANI_NODE", ""))
    if (not node.is_absolute() or node.name != "node" or
            not node.is_file() or not os.access(node, os.X_OK)):
        raise SystemExit("Qualified Node v24.24.0 not found. Set BTHWANI_NODE to its absolute executable path.")
    try:
        version = sp.check_output([node, "--version"], text=True).strip()
    except (OSError, sp.CalledProcessError):
        raise SystemExit("Cannot execute BTHWANI_NODE; select the qualified Node executable.") from None
    if version != "v24.24.0":
        raise SystemExit("Live development requires Node v24.24.0; select the qualified BTHWANI_NODE.")
    check_profile_ports()
    common = ensure_shared(selected_roles)
    launched_roles = []
    try:
        for role in selected_roles:
            app_config = apps[role]
            app_dir = root / "apps" / role
            ui_bin = app_dir / "node_modules/.bin" / ("vite" if role == "operator" else "expo")
            if role == "operator":
                credentials = (state / "operator.txt").read_text().splitlines()
                if len(credentials) != 2 or not all(credentials):
                    raise SystemExit("Invalid local synthetic operator account file.")
                did_launch = start(role, app_dir,
                                   [ui_bin, "--host", "127.0.0.1", "--port", str(app_config["ui_port"]), "--strictPort"],
                                   {"PATH": common["PATH"], "VITE_BTHWANI_DEV_LOGIN_ROLE": "operator",
                                    "VITE_BTHWANI_DEV_LOGIN_EMAIL": credentials[0],
                                    "VITE_BTHWANI_DEV_LOGIN_PASSWORD": credentials[1]}, wait_ready=False)
            else:
                credentials = (state / (role + ".txt")).read_text().splitlines()
                if len(credentials) != 2 or not all(credentials):
                    raise SystemExit(f"Invalid local synthetic {role} account file.")
                app_environment = {"PATH": common["PATH"], "EXPO_NO_TELEMETRY": "1", "EXPO_OFFLINE": "1",
                                   "EXPO_NO_DOTENV": "1",
                                   "EXPO_PUBLIC_API_URL": api, "EXPO_PUBLIC_IDENTITY_URL": identity,
                                   "EXPO_PUBLIC_CUSTOMER_ORIGIN": "http://" + apps["customer"]["host"],
                                   "EXPO_PUBLIC_ACCOUNT_RECOVERY_URL": "http://" + app_config["host"] + "/recovery",
                                   "EXPO_PUBLIC_BTHWANI_DEV_LOGIN_ROLE": role,
                                   "EXPO_PUBLIC_BTHWANI_DEV_LOGIN_EMAIL": credentials[0],
                                   "EXPO_PUBLIC_BTHWANI_DEV_LOGIN_PASSWORD": credentials[1]}
                did_launch = start(role, app_dir,
                                   [ui_bin, "start", "--dev-client", "--localhost",
                                    "--port", str(app_config["ui_port"]), "--max-workers", "2"],
                                   app_environment,
                                   wait_ready=False)
            if did_launch:
                launched_roles.append(role)
        for role in selected_roles:
            wait(*services[role])
            wait(gateway_port, "/", 200, host=apps[role]["host"])
    except BaseException:
        for role in launched_roles:
            if active(role):
                sp.run(["systemctl", "--user", "stop", unit(role)], check=False)
        raise
    for role in selected_roles:
        public = "http://" + apps[role]["host"]
        print(role.title(), public)
        if (state / (role + ".txt")).exists():
            print("Synthetic login stored in", state / (role + ".txt"))


def service_url(name):
    if name in apps:
        return f"http://{apps[name]['host']} (ui 127.0.0.1:{apps[name]['ui_port']})"
    if name == "payments":
        return "http://127.0.0.1:60283"
    if name == "gateway":
        return f"http://127.0.0.1:{gateway_port}"
    return api


parser = argparse.ArgumentParser()
parser.add_argument("action", choices=["up", "stop", "status", "logs", "check", "reset", "clean"])
parser.add_argument("services", nargs="*", choices=[*services, "all"])
parser.add_argument("--profile", help="Explicit isolated synthetic data profile for tests; defaults to development")
market_options = parser.add_mutually_exclusive_group()
market_options.add_argument("--market", action="store_true", help="Initialize the daily synthetic market in this profile")
market_options.add_argument("--no-market", action="store_true", help="Skip market initialization without deleting existing data")
parser.add_argument("--wallet-demo", action="store_true", help="Seed local synthetic Customer wallet transfers")
parser.add_argument("--own-store-checkout-demo", action="store_true",
                    help="Fund the synthetic Merchant owner Customer account for own-Store checkout")
parser.add_argument("--delivery-demo", action="store_true", help="Seed a synthetic paid order for the Customer and Captain previews")
parser.add_argument("--shift-demo", action="store_true", help="Prepare a synthetic active Captain shift and its delivery scenario")
parser.add_argument("--captain-service-demo", action="store_true", help="Prepare separate synthetic delivery and passenger Captains and a second Merchant")
parser.add_argument("--fare-demo", action="store_true", help="Prepare a synthetic requested ride for Captain fare offers")
parser.add_argument("--lot-expiry-demo", action="store_true", help="Prepare a synthetic lot nearing expiry")
parser.add_argument("--bilingual-demo", action="store_true", help="Prepare synthetic bilingual product content")
parser.add_argument("--import-demo", action="store_true", help="Prepare synthetic catalogue import products")
parser.add_argument("--readiness-demo", action="store_true", help="Prepare a synthetic contact-only Store for intake review")
parser.add_argument("--location-review-demo", action="store_true", help="Prepare a synthetic Store location review")
parser.add_argument("--staff-policy-demo", action="store_true", help="Publish the initial synthetic Store staff policy if absent")
parser.add_argument("--store-search-demo", action="store_true", help="Prepare synthetic Store search content")
parser.add_argument("--comparison-demo", action="store_true", help="Prepare synthetic products for comparison")
parser.add_argument("--offer-alert-demo", action="store_true", help="Prepare a synthetic Offer for price and restock alerts")
parser.add_argument("--private-image-demo", action="store_true", help="Prepare a private synthetic product for image upload")
parser.add_argument("--stock-advice-demo", action="store_true", help="Prepare a confirmed synthetic internal transfer for stock advice")
parser.add_argument("--unsafe-lot-demo", action="store_true", help="Prepare a synthetic lot for a Merchant sale stop")
parser.add_argument("--ride-tracking-demo", action="store_true", help="Prepare an active synthetic passenger ride for tracking sharing")
parser.add_argument("--delivery-tracking-demo", action="store_true", help="Prepare an authorized synthetic delivery for tracking sharing")
parser.add_argument("--store-ownership-demo", action="store_true", help="Prepare a second synthetic Merchant for Store ownership transfer")
parser.add_argument("--cod-discrepancy-demo", action="store_true", help="Prepare two delivered synthetic cash orders for Captain collection")
parser.add_argument("--merchant-agreement-demo", action="store_true", help="Prepare a synthetic Store agreement awaiting owner consent")
parser.add_argument("--checkout-choice-demo", action="store_true", help="Prepare the synthetic market payment-choice agreement")
parser.add_argument("--reschedule-demo", action="store_true", help="Prepare an assigned synthetic delivery for rescheduling")
parser.add_argument("--gift-credits-demo", action="store_true", help="Prepare a synthetic gift credit scenario")
parser.add_argument("--loyalty-earning-demo", action="store_true", help="Complete and settle a synthetic loyalty-earning Store Order")
parser.add_argument("--loyalty-budget-demo", action="store_true", help="Prepare a synthetic campaign budget pool")
parser.add_argument("--external-delivery-demo", action="store_true", help="Prepare a synthetic external delivery quote for the demo store")
parser.add_argument("--store-support-access-demo", action="store_true", help="Prepare a synthetic warranty case for explicit Store support delegation")
parser.add_argument("--support-temp-access-demo", action="store_true", help="Prepare a synthetic temporary read-only support access grant")
parser.add_argument("--support-conversations-demo", action="store_true", help="Prepare a synthetic Customer order support conversation")
parser.add_argument("--reservations-demo", action="store_true", help="Prepare a synthetic lodging offer for the Customer and Merchant reservation journey")
parser.add_argument("--developer-demo", action="store_true", help="Prepare scoped synthetic Store integration administration")
parser.add_argument("--custody-return-demo", action="store_true", help="Prepare a held synthetic delivery in Captain custody")
parser.add_argument("--order-safety-demo", action="store_true", help="Prepare a held synthetic market order for Support review")
parser.add_argument("--tip-demo", action="store_true", help="Prepare completed synthetic delivery and ride tip journeys")
args = parser.parse_args()
if args.action == "reset" and args.services:
    parser.error("reset accepts a profile, without service names")
if args.action == "clean" and args.services:
    parser.error("clean accepts no service names")
if args.action == "check" and any(name not in (*roles, "all") for name in args.services):
    parser.error("check accepts customer, merchant, captain, operator or all")
if (args.market or args.no_market) and args.action != "up":
    parser.error("market options require up")
if args.wallet_demo and args.action != "up":
    parser.error("--wallet-demo requires up")
if args.own_store_checkout_demo and args.action != "up":
    parser.error("--own-store-checkout-demo requires up")
if args.delivery_demo and args.action != "up":
    parser.error("--delivery-demo requires up")
if args.shift_demo and args.action != "up":
    parser.error("--shift-demo requires up")
if args.captain_service_demo and args.action != "up":
    parser.error("--captain-service-demo requires up")
if args.fare_demo and args.action != "up":
    parser.error("--fare-demo requires up")
if args.lot_expiry_demo and (args.action != "up" or args.no_market):
    parser.error("--lot-expiry-demo requires up with the synthetic market")
if args.bilingual_demo and (args.action != "up" or args.no_market):
    parser.error("--bilingual-demo requires up with the synthetic market")
if args.import_demo and (args.action != "up" or args.no_market):
    parser.error("--import-demo requires up with the synthetic market")
if args.location_review_demo and (args.action != "up" or args.no_market):
    parser.error("--location-review-demo requires up with the synthetic market")
if args.staff_policy_demo and (args.action != "up" or args.no_market):
    parser.error("--staff-policy-demo requires up with the synthetic market")
if args.store_search_demo and (args.action != "up" or args.no_market):
    parser.error("--store-search-demo requires up with the synthetic market")
if args.readiness_demo and (args.action != "up" or args.no_market):
    parser.error("--readiness-demo requires up with the synthetic market")
if args.comparison_demo and (args.action != "up" or args.no_market):
    parser.error("--comparison-demo requires up with the synthetic market")
if args.offer_alert_demo and (args.action != "up" or args.no_market):
    parser.error("--offer-alert-demo requires up with the synthetic market")
if args.private_image_demo and (args.action != "up" or args.no_market):
    parser.error("--private-image-demo requires up with the synthetic market")
if args.stock_advice_demo and (args.action != "up" or args.no_market):
    parser.error("--stock-advice-demo requires up with the synthetic market")
if args.unsafe_lot_demo and (args.action != "up" or args.no_market):
    parser.error("--unsafe-lot-demo requires up with the synthetic market")
if args.ride_tracking_demo and (args.action != "up" or args.no_market):
    parser.error("--ride-tracking-demo requires up with the synthetic market")
if args.delivery_tracking_demo and (args.action != "up" or args.no_market):
    parser.error("--delivery-tracking-demo requires up with the synthetic market")
if args.store_ownership_demo and (args.action != "up" or args.no_market):
    parser.error("--store-ownership-demo requires up with the synthetic market")
if args.cod_discrepancy_demo and (args.action != "up" or args.no_market):
    parser.error("--cod-discrepancy-demo requires up with the synthetic market")
if args.merchant_agreement_demo and (args.action != "up" or args.no_market):
    parser.error("--merchant-agreement-demo requires up with the synthetic market")
if args.checkout_choice_demo and (args.action != "up" or args.no_market):
    parser.error("--checkout-choice-demo requires up with the synthetic market")
if args.developer_demo and (args.action != "up" or args.no_market):
    parser.error("--developer-demo requires up with the synthetic market")
if args.reschedule_demo and (args.action != "up" or args.no_market):
    parser.error("--reschedule-demo requires up with the synthetic market")
if (args.loyalty_earning_demo or args.gift_credits_demo or args.loyalty_budget_demo or args.external_delivery_demo or args.support_temp_access_demo or args.store_support_access_demo) and (args.action != "up" or args.no_market):
    parser.error("synthetic domain demo flags require up with the synthetic market")
if args.support_conversations_demo and (args.action != "up" or args.no_market):
    parser.error("--support-conversations-demo requires up with the synthetic market")
if args.reservations_demo and (args.action != "up" or args.no_market):
    parser.error("--reservations-demo requires up with the synthetic market")
if args.custody_return_demo and args.action != "up":
    parser.error("--custody-return-demo requires up")
if args.custody_return_demo and args.no_market:
    parser.error("--custody-return-demo requires the synthetic market")
if args.order_safety_demo and args.action != "up":
    parser.error("--order-safety-demo requires up")
if args.order_safety_demo and args.no_market:
    parser.error("--order-safety-demo requires the synthetic market")
if args.tip_demo and args.action != "up":
    parser.error("--tip-demo requires up")
if args.action == "up":
    if not args.services:
        selected_roles = ["customer"]
    else:
        selected_roles = []
        for item in args.services:
            if item == "all":
                for role in roles:
                    if role not in selected_roles:
                        selected_roles.append(role)
            elif item in roles:
                if item not in selected_roles:
                    selected_roles.append(item)
            else:
                parser.error("select merchant, customer, captain, operator or all")
os.umask(0o077)
profile = args.profile if args.profile is not None else "development"
market_enabled = args.checkout_choice_demo or args.loyalty_earning_demo or args.market or args.developer_demo or args.store_ownership_demo or args.merchant_agreement_demo or args.custody_return_demo or args.reschedule_demo or args.gift_credits_demo or args.loyalty_budget_demo or args.external_delivery_demo or args.support_temp_access_demo or args.store_support_access_demo or args.support_conversations_demo or args.reservations_demo or args.cod_discrepancy_demo or args.delivery_tracking_demo or args.ride_tracking_demo or args.lot_expiry_demo or args.unsafe_lot_demo or args.stock_advice_demo or args.private_image_demo or args.offer_alert_demo or args.comparison_demo or args.bilingual_demo or args.import_demo or args.readiness_demo or args.location_review_demo or args.store_search_demo or args.staff_policy_demo or (profile == "development" and not args.no_market)
if not re.fullmatch(r"[a-z][a-z0-9-]{0,23}", profile):
    parser.error("invalid local profile name")
state = base_state if profile == "default" else base_state.with_name(base_state.name + "-" + profile)
project = "bthwani-live-" + state.name
compose = ["docker", "compose", "--env-file", "/dev/null", "-p", project, "-f", "infra/dev/compose.yaml"]
if args.action == "check" and not state.is_dir():
    raise SystemExit(f"Local profile {profile} does not exist. Start the required app with ./dev live up ROLE.")
if state.is_symlink():
    raise SystemExit("Refusing to use a symlinked local state directory.")
base_state.mkdir(parents=True, exist_ok=True)
state.mkdir(parents=True, exist_ok=True)
env["LIVE_STATE"] = str(state)
if args.action != "check":
    print("Local synthetic profile:", profile, flush=True)
# All profiles of this checkout share the loopback listeners and source tree.
with (base_state / "lifecycle.lock").open("a") as lock:
    fcntl.flock(lock, fcntl.LOCK_EX)
    reset_marker = base_state / (profile + "-reset-in-progress")
    if args.action == "up" and reset_marker.exists():
        raise SystemExit(f"Reset incomplete. Retry ./dev live reset --profile {profile} before starting it.")
    if args.action not in ("up", "reset"):
        if not args.services or "all" in args.services:
            names = list(reversed(services))
        else:
            names = []
            for item in args.services:
                if item not in names:
                    names.append(item)
    if args.action == "clean":
        print("Removed abandoned Docker test containers:", reap_docker_tests())
    elif args.action == "reset":
        owned_units = []
        runtime_dir = Path("/run/user") / str(os.getuid())
        for name in ("browser", "android-bridge", *reversed(services)):
            service = unit(name)
            result = sp.run(["systemctl", "--user", "show", service, "-p", "LoadState",
                             "-p", "Transient", "-p", "FragmentPath"],
                            check=True, capture_output=True, text=True)
            properties = dict(line.split("=", 1) for line in result.stdout.splitlines() if "=" in line)
            if properties.get("LoadState") == "not-found":
                continue
            if (properties.get("LoadState") != "loaded" or properties.get("Transient") != "yes"
                    or properties.get("FragmentPath") != str(runtime_dir / "systemd/transient" / service)):
                raise SystemExit(f"Refusing to reset with non-owned service {service}.")
            owned_units.append(service)
        volume = project + "_data"
        found = sp.check_output(["docker", "volume", "ls", "--filter", f"name=^{volume}$",
                                 "--format", "{{.Name}}"], text=True).splitlines()
        if found:
            owner = sp.check_output(["docker", "volume", "inspect", volume, "--format",
                                     '{{index .Labels "com.docker.compose.project"}} '
                                     '{{index .Labels "com.docker.compose.volume"}}'], text=True).strip()
            if found != [volume] or owner != project + " data":
                raise SystemExit(f"Refusing to reset with non-owned volume {volume}.")
        # A failed reset must never leave an old migration record attached to
        # a new database. Retrying this profile completes its reset.
        reset_marker.touch()
        for service in owned_units:
            run("systemctl", "--user", "stop", service)
        run(*compose, "down", "--volumes")
        if state == base_state:
            # The legacy default profile shares its directory with the lock
            # and reset markers. Keep these lifecycle files in place.
            for child in state.iterdir():
                if child.name in ("lifecycle.lock", "docker-tests") or child.name.endswith("-reset-in-progress"):
                    continue
                if child.is_dir() and not child.is_symlink():
                    shutil.rmtree(child)
                else:
                    child.unlink()
        else:
            shutil.rmtree(state)
            state.mkdir(mode=0o700)
        reset_marker.unlink()
        print(f"Local profile {profile} reset. Run ./dev live up all --profile {profile} to rebuild it.")
    elif args.action == "up":
        isolation_error = check_local_isolation_env(env)
        if isolation_error:
            raise SystemExit(isolation_error)
        reap_docker_tests()
        up(selected_roles)
        if any(role != "operator" for role in selected_roles):
            from android import connect
            start_android_bridge()
            connect(root, selected_roles, apps, [60282, 60281])
        open_apps(selected_roles)
    elif args.action == "stop":
        if active("browser") and (not args.services or "all" in args.services or any(role in args.services for role in roles)):
            run("systemctl", "--user", "stop", unit("browser"))
        if (not args.services or "all" in args.services) and active("android-bridge"):
            run("systemctl", "--user", "stop", unit("android-bridge"))
        for name in names:
            if active(name):
                run("systemctl", "--user", "stop", unit(name))
        if not any(active(role) for role in ("customer", "merchant", "captain")) and active("android-bridge"):
            run("systemctl", "--user", "stop", unit("android-bridge"))
        if not args.services or "all" in args.services:
            stop_compose(compose, run)
    elif args.action == "check":
        from runtime_check import check_probe, smoke_probes

        isolation_error = check_local_isolation_env(env)
        if isolation_error:
            raise SystemExit(isolation_error)

        selected = list(roles) if "all" in args.services else list(dict.fromkeys(args.services))
        if not selected:
            selected = [role for role in roles if active(role)]
        if not selected:
            raise SystemExit("No local apps are running. Start one with ./dev live up ROLE.")
        stopped = [name for name in ("api", "gateway", "payments", *selected) if not active(name)]
        if stopped:
            raise SystemExit("Local services stopped: " + ", ".join(stopped) + ". Start the selected app first.")
        schema, message = check_schema_state(root / "backend", root / "backend/database/migrations.sha256", state / "applied")
        if schema != "ok":
            raise SystemExit(message)
        api_error = current_build_error(root / "backend", state / "applied")
        if api_error:
            raise SystemExit(api_error)
        try:
            running = set(sp.check_output([*compose, "ps", "--status", "running", "--services"],
                                          text=True, stderr=sp.DEVNULL).splitlines())
        except (OSError, sp.CalledProcessError):
            raise SystemExit("Cannot inspect the selected local Compose profile.") from None
        if not {"db", "identity", "local-bridge"}.issubset(running):
            raise SystemExit("The selected local database, identity or bridge service is stopped.")
        failures = 0
        probes = smoke_probes(apps, selected, gateway_port, api_port, identity_port, services["payments"][0])
        for probe in probes:
            error = check_probe(probe)
            if error:
                print(f"FAIL {probe.name} — {error}")
            failures += error is not None
        if failures:
            raise SystemExit(1)
        print(f"PASS local runtime ({len(probes)} checks)")
    elif args.action == "status":
        schema_msg = schema_status(root / "backend", root / "backend/database/migrations.sha256", state / "applied")
        print(schema_msg, flush=True)
        api_current = current_build_error(root / "backend", state / "applied") is None
        api_ready = active("api") and ready(*services["api"]) and api_current
        for name in names:
            if not active(name):
                st = "stopped"
            elif name == "api" and not api_current:
                st = "stale-build"
            elif ready(*services[name]):
                st = "ready"
            elif name == "gateway" and not api_ready:
                st = "waiting-for-api"
            else:
                st = "unavailable"
            print(name, st, service_url(name))
            if name == "gateway" and st == "waiting-for-api":
                if "matches recorded activation" in schema_msg:
                    print("  hint: API not ready; inspect with ./dev live logs api")
                else:
                    print(f"  hint: {schema_msg}")
            if name in roles and (state / (name + ".txt")).exists():
                print(f"  login: {state / (name + '.txt')}")
        if active("browser"):
            try:
                browser_result = json.loads((state / "browser-ready.json").read_text())
            except (OSError, json.JSONDecodeError):
                browser_result = {}
            print("browser", "open" if browser_result.get("ready") else "starting")
            for role, signed_in in browser_result.get("roles", {}).items():
                print(f"  {role}: {'signed in' if signed_in else 'open; sign-in needs attention'}")
        else:
            print("browser stopped")
        run(*compose, "ps")
    else:
        for name in names:
            run("journalctl", "--user", "-u", unit(name), "--no-pager", "-n", "25")
