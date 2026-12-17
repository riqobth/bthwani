"""Persistent, loopback-only synthetic Expo development on Linux."""
import argparse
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
import time
import tempfile
import urllib.error
import urllib.request
from uuid import UUID

from build import check_schema, schema_status
from lifecycle import service_start_action

root = Path.cwd()
base_state = Path.home() / ".local/state/bthwani" / hashlib.sha256(bytes(root)).hexdigest()[:12]
origin = "http://127.0.0.1:60279"
identity = "http://127.0.0.1:60281"
api = "http://127.0.0.1:60282"
apps = {
    "customer": {"ui_port": 61100, "gateway_port": 60279, "gateway_service": "gateway",
                 "mode": "metro", "ready_path": "/status"},
    "merchant": {"ui_port": 61101, "gateway_port": 61001, "gateway_service": "gateway-merchant",
                 "mode": "metro", "ready_path": "/status"},
    "captain": {"ui_port": 61102, "gateway_port": 61002, "gateway_service": "gateway-captain",
                "mode": "metro", "ready_path": "/status"},
    "operator": {"ui_port": 61103, "gateway_port": 61003, "gateway_service": "gateway-operator",
                 "mode": "vite", "ready_path": "/"},
}
roles = tuple(apps)
services = {"api": (60282, "/stores", 401),
            **{role: (app["ui_port"], app["ready_path"], 200) for role, app in apps.items()},
            **{app["gateway_service"]: (app["gateway_port"], "/stores", 401)
               for app in apps.values()}}
env = os.environ
http = urllib.request.build_opener(urllib.request.ProxyHandler({}))


def run(*args, **kwargs):
    return sp.run(args, check=True, **kwargs)


def config():
    path = state / "local.json"
    if not path.exists():
        with path.open("x") as f:
            json.dump({k: secrets.token_hex(16) for k in
                       ["admin", "runtime", "kratos", "cookie", "cipher", "password"]}, f)
    keys = json.loads(path.read_text())
    (state / "password").write_text(keys["admin"])
    (state / "init.sql").write_text(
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
    (folder / "kratos.json").write_text(json.dumps(cfg))
    shutil.copyfile("infra/dev/identity/identity.schema.json", folder / "identity.schema.json")
    # Container users need read access inside their individual mounts.
    # The enclosing state directory stays private to the host user.
    for file in [state / "password", state / "init.sql", *folder.iterdir()]:
        file.chmod(0o644)
    return keys


def ready(port, path, expected):
    try:
        with http.open(f"http://127.0.0.1:{port}{path}", timeout=2) as response:
            return response.status == expected
    except urllib.error.HTTPError as e:
        return e.code == expected
    except OSError:
        return False


def wait(port, path, expected):
    for _ in range(90):
        if ready(port, path, expected):
            return
        time.sleep(.5)
    raise SystemExit(f"Port {port} failed readiness. Inspect ./dev live status and logs.")


def unit(name):
    if name not in services:
        raise ValueError("unknown development service")
    if not re.fullmatch(r"bthwani-live-[0-9a-f]{12}(?:-[a-z][a-z0-9-]{0,23})?", project):
        raise ValueError("invalid development project")
    return project + "-" + name + ".service"


def active(name):
    return sp.run(["systemctl", "--user", "is-active", "--quiet", unit(name)]).returncode == 0


def start(name, cwd, command, extra):
    action = service_start_action(active(name), ready(*services[name]))
    if action == "restart":
        # An owned supervisor can remain active after its child failed to build.
        # Once schema and dependency preflights have passed, replace that stale
        # process instead of reporting a misleading readiness timeout.
        run("systemctl", "--user", "stop", unit(name))
    if action != "reuse":
        port = services[name][0]
        try:
            with socket.socket() as sock:
                sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
                sock.bind(("127.0.0.1", port))
        except OSError:
            raise SystemExit(f"Port {port} became unavailable before starting {name}.") from None
        settings = state / (name + ".env")
        settings.write_text("".join(f"{k}={v}\n" for k, v in extra.items()))
        run("systemd-run", "--user", "--collect", "--unit", unit(name),
            "--working-directory", cwd, "-p", "EnvironmentFile=" + str(settings),
            "-p", "TimeoutStopSec=10", *command)
    wait(*services[name])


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


def seed(keys):
    if (state / "seeded").exists():
        return
    email = "merchant-" + state.name + "@example.invalid"
    subject = register(email, keys["password"])
    sql = f"""BEGIN;
    INSERT INTO identity.people VALUES (1) ON CONFLICT DO NOTHING;
    INSERT INTO identity.identity_links VALUES ('{subject}',1) ON CONFLICT DO NOTHING;
    INSERT INTO merchants.merchants VALUES (101,1,'active') ON CONFLICT DO NOTHING;
    INSERT INTO merchants.stores VALUES (10,'متجر تجريبي') ON CONFLICT DO NOTHING;
    INSERT INTO merchants.store_owners VALUES (10,101) ON CONFLICT DO NOTHING;
    INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (1,10) ON CONFLICT DO NOTHING;
    COMMIT;"""
    run(*compose, "exec", "-T", "db", "psql", "-X", "-v", "ON_ERROR_STOP=1",
        "-U", "postgres", "-d", "stores", input=sql, text=True)
    (state / "merchant.txt").write_text(email + "\n" + keys["password"] + "\n")
    (state / "seeded").touch()


def seed_operator():
    path = state / "operator.txt"
    if path.exists():
        return
    email = "operator-" + state.name + "@example.invalid"
    password = secrets.token_hex(16)
    subject = register(email, password)
    sql = f"""BEGIN;
    INSERT INTO identity.people VALUES (5) ON CONFLICT DO NOTHING;
    INSERT INTO identity.identity_links VALUES ('{subject}',5) ON CONFLICT DO NOTHING;
    INSERT INTO operators.operators VALUES (201,5,'active') ON CONFLICT DO NOTHING;
    COMMIT;"""
    run(*compose, "exec", "-T", "db", "psql", "-X", "-v", "ON_ERROR_STOP=1",
        "-U", "postgres", "-d", "stores", input=sql, text=True)
    path.write_text(email + "\n" + password + "\n")


def delivery_demo():
    participants = {}
    for role in ("customer", "captain"):
        path = state / (role + ".txt")
        if not path.exists():
            with path.open("x") as f:
                f.write(f"{role}-{state.name}@example.invalid\n{secrets.token_hex(16)}\n")
        participants[role] = register(*path.read_text().splitlines())
    sql = Path("infra/dev/delivery-demo.sql").read_text()
    for role, subject in participants.items():
        sql = sql.replace("@" + role, str(subject))
    run(*compose, "exec", "-T", "db", "psql", "-X", "-v", "ON_ERROR_STOP=1",
        "-U", "postgres", "-d", "stores", input=sql, text=True)


def check_profile_ports():
    # Profiles isolate state, not ports. Fail before migrations if another
    # environment owns any of the shared loopback listeners.
    running = set(sp.check_output([*compose, "ps", "--status", "running", "--services"],
                                  text=True).splitlines())
    ports = {60280: "db" in running, 60281: "identity" in running,
             60282: active("api"),
             # A prior session may still use the former single-UI port.
             60283: any(active(role) and ready(60283, app["ready_path"], 200)
                        for role, app in apps.items())}
    ports.update({app["ui_port"]: active(role) for role, app in apps.items()})
    ports.update({app["gateway_port"]: active(app["gateway_service"]) for app in apps.values()})
    for port, owned in ports.items():
        if not owned:
            try:
                with socket.socket() as sock:
                    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
                    sock.bind(("127.0.0.1", port))
            except OSError:
                raise SystemExit(f"Port {port} is in use outside profile {profile}; stop its owning environment first.") from None


def up(role):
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
    role = role or "customer"
    cache = Path(env["BTHWANI_CACHE"])
    common = dict(PATH=str(Path(env["BTHWANI_NODE"]).parent) + ":" +
                  str(Path(env["BTHWANI_GO"]).parent) + ":" + env["PATH"],
                  GOMODCACHE=str(cache / "gomod"), GOCACHE=str(cache / "gobuild"),
                  GOPROXY="off", GOTOOLCHAIN="local", LIVE_STATE=str(state))
    env.update(common)
    manifest = root / "infra/dev/migrations.sha256"
    schema = check_schema(root / "backend", manifest)
    applied = state / "applied"
    if applied.exists() and not schema.startswith(applied.read_bytes()):
        raise SystemExit("Applied migration history changed. Restore the original files.")
    if active("api") and (not applied.exists() or schema != applied.read_bytes()):
        run("systemctl", "--user", "stop", unit("api"))
    dependencies = [Path(n) for n in ("package.json", "pnpm-lock.yaml", "pnpm-workspace.yaml")]
    for folder in ("apps", "packages"):
        dependencies.extend(sorted(Path(folder).glob("*/package.json")))
    fingerprint = hashlib.sha256(b"".join(p.read_bytes() for p in dependencies)).digest()
    installed = state / "installed"
    ui_bin = root / "apps" / role / "node_modules/.bin" / ("vite" if role == "operator" else "expo")
    if (not installed.exists() or installed.read_bytes() != fingerprint
            or not ui_bin.is_file()):
        if active(role):
            run("systemctl", "--user", "stop", unit(role))
        run(env["BTHWANI_PNPM"], "install", "--offline", "--frozen-lockfile",
            "--ignore-scripts", "--strict-peer-dependencies", "--store-dir", cache / "pnpm-store",
            env={**env, "XDG_CACHE_HOME": str(cache / "npm-cache"),
                 "XDG_DATA_HOME": str(cache / "npm-data")}, stdin=sp.DEVNULL)
        installed.write_bytes(fingerprint)
    keys = config()
    run("go", "build", "-mod=readonly", "-o", state / "migrate", ".", cwd="tools/locked-migrate")
    run("go", "build", "-o", state / "gateway", "infra/dev/gateway/main.go")
    run(*compose, "up", "-d", "--wait", "--pull", "never", "db")
    dsn = "postgres://{}:{}@127.0.0.1:60280/stores?sslmode=disable"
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
    if not ready(60281, "/health/ready", 200):
        run(*compose, "run", "--rm", "--pull", "never", "identity", "migrate",
            "sql", "-e", "--yes", "--config", "/probe/kratos.json", stdout=sp.DEVNULL)
    run(*compose, "up", "-d", "--pull", "never", "identity")
    wait(60281, "/health/ready", 200)
    seed(keys)
    if role == "operator":
        seed_operator()
    if args.delivery_demo:
        delivery_demo()
    tools = {k: env["BTHWANI_" + k] for k in ("SQLC", "OAPI", "TS_OPENAPI")}
    browser_origins = ",".join("http://127.0.0.1:" + str(app["gateway_port"]) for app in apps.values())
    api_config = state / "api.browser-origins"
    if active("api") and (not api_config.exists() or api_config.read_text() != browser_origins):
        run("systemctl", "--user", "stop", unit("api"))
    start("api", root / "backend", [env["BTHWANI_AIR"], "-c", ".air.toml"],
          {**common, **{"BTHWANI_" + k: v for k, v in tools.items()},
           "BTHWANI_API_SYNTHETIC_LOCAL": "1", "BTHWANI_API_RUNTIME_DSN": dsn.format("scope_runtime", keys["runtime"]),
           "BTHWANI_API_IDENTITY_URL": identity, "BTHWANI_API_LISTEN": "127.0.0.1:60282",
           "BTHWANI_API_BROWSER_ORIGINS": browser_origins})
    api_config.write_text(browser_origins)
    app_config = apps[role]
    app_dir = root / "apps" / role
    if role == "operator":
        start(role, app_dir, [ui_bin, "--host", "127.0.0.1", "--port", str(app_config["ui_port"]), "--strictPort"],
              {"PATH": common["PATH"]})
    else:
        start(role, app_dir, [ui_bin, "start", "--localhost",
              "--port", str(app_config["ui_port"]), "--max-workers", "4"],
              {"PATH": common["PATH"], "EXPO_NO_TELEMETRY": "1", "EXPO_OFFLINE": "1",
               "EXPO_PUBLIC_API_URL": api, "EXPO_PUBLIC_IDENTITY_URL": identity})
    # Replacing a running Go binary on disk leaves the old routes in memory.
    ui_mode = app_config["mode"]
    public = "http://127.0.0.1:" + str(app_config["gateway_port"])
    gateway_name = app_config["gateway_service"]
    gateway_version = hashlib.sha256((state / "gateway").read_bytes() + ui_mode.encode() +
                                     public.encode() + str(app_config["ui_port"]).encode()).digest()
    running_version = state / (gateway_name + ".running")
    if active(gateway_name) and (not running_version.exists() or running_version.read_bytes() != gateway_version):
        run("systemctl", "--user", "stop", unit(gateway_name))
    start(gateway_name, root, [state / "gateway"],
          {"DEV_ORIGIN": public, "DEV_API": api, "DEV_METRO": "http://127.0.0.1:" + str(app_config["ui_port"]),
           "DEV_UI_MODE": ui_mode, "DEV_REPO_ROOT": str(root)})
    running_version.write_bytes(gateway_version)
    wait(app_config["gateway_port"], "/", 200)
    print(role.title(), public)
    if (state / (role + ".txt")).exists():
        print("Synthetic login stored in", state / (role + ".txt"))


parser = argparse.ArgumentParser()
parser.add_argument("action", choices=["up", "stop", "status", "logs"])
parser.add_argument("service", nargs="?", choices=list(services))
parser.add_argument("--profile", help="Isolated local synthetic data profile; defaults to the locally selected profile or default")
parser.add_argument("--delivery-demo", action="store_true", help="Seed a synthetic paid order for the Customer and Captain previews")
args = parser.parse_args()
if args.delivery_demo and args.action != "up":
    parser.error("--delivery-demo requires up")
if args.action == "up" and args.service and args.service not in roles:
    parser.error("select merchant, customer, captain or operator")
os.umask(0o077)
selection = base_state / "active-profile"
profile = args.profile if args.profile is not None else (selection.read_text().strip() if selection.exists() else "default")
if not re.fullmatch(r"[a-z][a-z0-9-]{0,23}", profile):
    parser.error("invalid local profile name")
state = base_state if profile == "default" else base_state.with_name(base_state.name + "-" + profile)
project = "bthwani-live-" + state.name
compose = ["docker", "compose", "--env-file", "/dev/null", "-p", project, "-f", "infra/dev/compose.yaml"]
base_state.mkdir(parents=True, exist_ok=True)
state.mkdir(parents=True, exist_ok=True)
env["LIVE_STATE"] = str(state)
print("Local synthetic profile:", profile, flush=True)
# All profiles of this checkout share the loopback listeners and source tree.
with (base_state / "lifecycle.lock").open("w") as lock:
    fcntl.flock(lock, fcntl.LOCK_EX)
    if args.service in roles:
        names = [args.service, apps[args.service]["gateway_service"]]
    else:
        names = [args.service] if args.service else list(reversed(services))
    if args.action == "up":
        if (state / "preserved").exists():
            raise SystemExit(f"Profile {profile} is preserved; use the active synthetic preview. Resume saved data only after explicit recovery/upgrade qualification.")
        up(args.service)
    elif args.action == "stop":
        for name in names:
            if active(name):
                run("systemctl", "--user", "stop", unit(name))
        if not args.service:
            run(*compose, "stop")
    elif args.action == "status":
        if (state / "preserved").exists():
            print("Preserved data profile: startup disabled")
        print(schema_status(root / "backend", root / "infra/dev/migrations.sha256", state / "applied"), flush=True)
        for name in names:
            print(name, "stopped" if not active(name) else "ready" if ready(*services[name]) else "unavailable")
        run(*compose, "ps")
    else:
        for name in names:
            run("journalctl", "--user", "-u", unit(name), "--no-pager", "-n", "25")
