"""Live startup must reject an invalid interpreter before touching services."""
import os
import hashlib
from pathlib import Path
import subprocess
import shutil
import sys
import tempfile
import unittest
import runpy
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]


class LivePreflightTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="bthwani-live-preflight-")
        self.addCleanup(self.temp.cleanup)
        self.home = Path(self.temp.name) / "home"
        self.home.mkdir()
        self.root = Path(self.temp.name) / "product"
        # A regression must never reach the real checkout or its live services.
        (self.root / "infra/dev").mkdir(parents=True)
        for name in ("dev", "infra/dev/live.py", "infra/dev/build.py", "infra/dev/sql_sources.py", "infra/dev/sqlc_schema.py", "infra/dev/lifecycle.py", "infra/dev/synthetic_accounts.py"):
            shutil.copyfile(ROOT / name, self.root / name)
        self.env = {**os.environ, "HOME": str(self.home), "PATH": str(self.home / "empty-bin")}

    def run_up(self, *extra):
        return subprocess.run([sys.executable, str(self.root / "dev"), "live", "up", "captain", *extra],
                              cwd=self.root, env=self.env, capture_output=True, text=True, timeout=10)

    def fake_node(self, path):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("#!/bin/sh\nprintf 'v0.0.0\\n'\n")
        path.chmod(0o700)

    def test_missing_explicit_node_fails_before_startup(self):
        self.env["BTHWANI_NODE"] = str(self.home / "missing/node")
        result = self.run_up()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Qualified Node v24.24.0 not found", result.stderr)
        self.assertNotIn("Traceback", result.stderr)

    def test_incompatible_node_fails_before_startup(self):
        path = self.home / "explicit/node"
        self.fake_node(path)
        self.env["BTHWANI_NODE"] = str(path)
        result = self.run_up()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Live development requires Node v24.24.0", result.stderr)
        self.assertNotIn("Traceback", result.stderr)

    def test_invalid_profile_rejected_without_state_creation(self):
        result = self.run_up("--profile", "../outside")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("invalid local profile name", result.stderr)
        self.assertFalse((self.home / ".local/state/bthwani").exists())

    def test_daily_profile_is_fixed_and_legacy_selection_is_ignored(self):
        base = self.home / ".local/state/bthwani" / hashlib.sha256(bytes(self.root)).hexdigest()[:12]
        base.mkdir(parents=True)
        (base / "active-profile").write_text("preview\n")
        (base / "applied").write_text("original schema")
        self.env["BTHWANI_NODE"] = str(self.home / "missing/node")
        result = self.run_up()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Local synthetic profile: development", result.stdout)
        self.assertIn("Qualified Node v24.24.0 not found", result.stderr)
        self.assertEqual((base / "applied").read_text(), "original schema")
        self.assertTrue(base.with_name(base.name + "-development").is_dir())
        self.assertFalse(base.with_name(base.name + "-preview").exists())
        explicit = self.run_up("--profile", "preview")
        self.assertIn("Local synthetic profile: preview", explicit.stdout)
        self.assertTrue(base.with_name(base.name + "-preview").is_dir())
        result = self.run_up("--profile", "default")
        self.assertIn("Local synthetic profile: default", result.stdout)
        self.assertEqual((base / "active-profile").read_text(), "preview\n")

    def test_legacy_preserved_marker_does_not_block_local_start(self):
        base = self.home / ".local/state/bthwani" / hashlib.sha256(bytes(self.root)).hexdigest()[:12]
        base.mkdir(parents=True)
        (base / "preserved").touch()
        (base / "applied").write_text("saved schema")
        (base / "active-profile").write_text("preview\n")
        self.env["BTHWANI_NODE"] = str(self.home / "missing/node")
        selected = self.run_up("--profile", "default")
        self.assertNotEqual(selected.returncode, 0)
        self.assertIn("Qualified Node v24.24.0 not found", selected.stderr)
        self.assertNotIn("is preserved", selected.stderr)
        self.assertEqual((base / "applied").read_text(), "saved schema")
        allowed = self.run_up()
        self.assertIn("Qualified Node v24.24.0 not found", allowed.stderr)
        self.assertNotIn("is preserved", allowed.stderr)

    def reset_fixture(self, docker_exit=0):
        base = self.home / ".local/state/bthwani" / hashlib.sha256(bytes(self.root)).hexdigest()[:12]
        state = base.with_name(base.name + "-development")
        state.mkdir(parents=True)
        (state / "fixture-data").write_text("synthetic")
        legacy = base.with_name(base.name + "-preview")
        legacy.mkdir()
        (legacy / "fixture-data").write_text("keep")
        bin_dir = self.home / "empty-bin"
        bin_dir.mkdir()
        log = self.home / "commands.log"
        self.env["LIVE_TEST_LOG"] = str(log)
        for name, body in {
            "systemctl": "printf 'LoadState=not-found\\nActiveState=inactive\\n'\n",
            "docker": f'printf "%s\\n" "$*" >> "$LIVE_TEST_LOG"\n'
                      f'case "$*" in *"down --volumes"*) exit {docker_exit} ;; esac\nexit 0\n',
        }.items():
            path = bin_dir / name
            path.write_text("#!/bin/sh\n" + body)
            path.chmod(0o700)
        return base, state, legacy, log

    def live_command(self, *args):
        return subprocess.run([sys.executable, str(self.root / "dev"), "live", *args],
                              cwd=self.root, env=self.env, capture_output=True, text=True, timeout=10)

    def test_reset_needs_no_confirmation_and_rejects_services(self):
        _, state, legacy, log = self.reset_fixture()
        self.assertNotEqual(self.live_command("reset", "customer").returncode, 0)
        self.assertNotEqual(self.live_command("reset", "--profile", "../outside").returncode, 0)
        self.assertFalse(log.exists())
        self.assertEqual((state / "fixture-data").read_text(), "synthetic")
        self.assertEqual((legacy / "fixture-data").read_text(), "keep")
        result = self.live_command("reset")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse((state / "fixture-data").exists())

    def test_reset_selected_profile_leaves_other_local_profiles_unchanged(self):
        base, state, legacy, log = self.reset_fixture()
        result = self.live_command("reset", "--profile", "preview")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse((legacy / "fixture-data").exists())
        self.assertEqual((state / "fixture-data").read_text(), "synthetic")
        self.assertIn(base.name + "-preview", log.read_text())

    def test_reset_legacy_default_keeps_lifecycle_lock_and_other_profiles(self):
        base, state, legacy, log = self.reset_fixture()
        base.mkdir(parents=True, exist_ok=True)
        (base / "fixture-data").write_text("legacy")
        result = self.live_command("reset", "--profile", "default")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse((base / "fixture-data").exists())
        self.assertTrue((base / "lifecycle.lock").exists())
        self.assertTrue((state / "fixture-data").exists())
        self.assertTrue((legacy / "fixture-data").exists())
        self.assertIn("bthwani-live-" + base.name, log.read_text())

    def test_reset_refuses_symlinked_profile(self):
        _, state, legacy, log = self.reset_fixture()
        outside = self.home / "outside"
        outside.mkdir()
        (outside / "fixture-data").write_text("keep")
        shutil.rmtree(legacy)
        legacy.symlink_to(outside, target_is_directory=True)
        result = self.live_command("reset", "--profile", "preview")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("symlinked", result.stderr)
        self.assertFalse(log.exists())
        self.assertEqual((outside / "fixture-data").read_text(), "keep")
        self.assertTrue((state / "fixture-data").exists())

    def test_reset_only_removes_canonical_synthetic_state(self):
        base, state, legacy, log = self.reset_fixture()
        result = self.live_command("reset")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse((state / "fixture-data").exists())
        self.assertEqual((legacy / "fixture-data").read_text(), "keep")
        self.assertFalse((base / "development-reset-in-progress").exists())
        self.assertIn("down --volumes", log.read_text())
        self.assertIn(base.name + "-development", log.read_text())

    def test_interrupted_reset_blocks_startup_until_reset_is_retried(self):
        base, state, _, _ = self.reset_fixture(docker_exit=1)
        self.assertNotEqual(self.live_command("reset").returncode, 0)
        self.assertTrue((base / "development-reset-in-progress").exists())
        self.assertTrue((state / "fixture-data").exists())
        result = self.run_up()
        self.assertIn("Reset incomplete", result.stderr)
        docker = self.home / "empty-bin/docker"
        docker.write_text('#!/bin/sh\nexit 0\n')
        retried = self.live_command("reset")
        self.assertEqual(retried.returncode, 0, retried.stderr)
        self.assertFalse((base / "development-reset-in-progress").exists())
        self.assertFalse((state / "fixture-data").exists())

    def test_interrupted_profile_reset_does_not_block_other_profiles(self):
        base, state, legacy, _ = self.reset_fixture(docker_exit=1)
        failed = self.live_command("reset", "--profile", "preview")
        self.assertNotEqual(failed.returncode, 0)
        self.assertTrue((base / "preview-reset-in-progress").exists())
        self.assertIn("Reset incomplete", self.run_up("--profile", "preview").stderr)
        self.env["BTHWANI_NODE"] = str(self.home / "missing/node")
        self.assertIn("Qualified Node v24.24.0 not found", self.run_up().stderr)
        self.assertTrue((state / "fixture-data").exists())
        self.assertTrue((legacy / "fixture-data").exists())

    def test_reset_refuses_unowned_units_before_removing_data(self):
        base, state, _, log = self.reset_fixture()
        systemctl = self.home / "empty-bin/systemctl"
        systemctl.write_text("#!/bin/sh\nprintf 'LoadState=loaded\\nActiveState=active\\nTransient=no\\nFragmentPath=/etc/foreign.service\\n'\n")
        result = self.live_command("reset")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Refusing to reset", result.stderr)
        self.assertFalse(log.exists())
        self.assertTrue((state / "fixture-data").exists())
        self.assertFalse((base / "development-reset-in-progress").exists())

    def test_reset_refuses_unowned_volume(self):
        base, state, _, log = self.reset_fixture()
        docker = self.home / "empty-bin/docker"
        docker.write_text("#!/bin/sh\ncase \"$1 $2\" in\n"
                          f"'volume ls') printf '%s\\n' 'bthwani-live-{base.name}-development_data' ;;\n"
                          "'volume inspect') printf 'other-project data\\n' ;;\n"
                          "*) printf '%s\\n' \"$*\" >> \"$LIVE_TEST_LOG\" ;;\nesac\n")
        result = self.live_command("reset")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Refusing to reset", result.stderr)
        self.assertFalse(log.exists())
        self.assertTrue((state / "fixture-data").exists())

    def test_local_node_is_discovered_when_login_path_is_missing(self):
        self.env.pop("BTHWANI_NODE", None)
        self.fake_node(self.home / ".local/bin/node")
        result = self.run_up()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Live development requires Node v24.24.0", result.stderr)
        self.assertNotIn("Traceback", result.stderr)

    def test_status_uses_only_selected_development_service(self):
        bin_dir = self.home / "empty-bin"
        bin_dir.mkdir()
        log = self.home / "systemctl.log"
        for command, body in {
            "systemctl": "printf '%s\n' \"$@\" > \"$LIVE_TEST_LOG\"\nexit 3\n",
            "docker": "exit 0\n",
        }.items():
            script = bin_dir / command
            script.write_text("#!/bin/sh\n" + body)
            script.chmod(0o700)
        self.env["LIVE_TEST_LOG"] = str(log)
        result = subprocess.run(
            [sys.executable, str(self.root / "dev"), "live", "status", "merchant", "--profile", "preview"],
            cwd=self.root, env=self.env, capture_output=True, text=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr)
        checkout = hashlib.sha256(bytes(self.root)).hexdigest()[:12]
        self.assertEqual(log.read_text().splitlines(), [
            "--user", "is-active", "--quiet",
            f"bthwani-live-{checkout}-preview-merchant.service",
        ])
        self.assertIn("merchant stopped http://merchant.localhost:60279 (ui 127.0.0.1:61101)", result.stdout)

    def test_unknown_service_rejected_before_invoking_services(self):
        result = subprocess.run(
            [sys.executable, str(self.root / "dev"), "live", "status", "unknown-service"],
            cwd=self.root, env=self.env, capture_output=True, text=True, timeout=10)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("invalid choice", result.stderr)
        self.assertFalse((self.home / ".local/state/bthwani").exists())

    def prepare_running_fixture(self, role):
        """Model service discovery only; all service commands are isolated fakes."""
        bin_dir = self.home / "empty-bin"
        bin_dir.mkdir()
        log = self.home / "commands.log"
        self.env["LIVE_TEST_LOG"] = str(log)
        self.env["LIVE_TEST_ROLE"] = role
        # These fixtures model service discovery and migration state. A real
        # preview may own the fixed loopback ports on the host. Probe ephemeral
        # ports in the fixture subprocess so host listeners cannot mask the
        # migration preflight assertions. Production port checks remain intact.
        python_fixture = self.home / "fixture-python"
        python_fixture.mkdir()
        (python_fixture / "sitecustomize.py").write_text(
            "import socket\n"
            "class FixtureSocket(socket.socket):\n"
            "    def bind(self, address):\n"
            "        if self.family == socket.AF_INET and isinstance(address, tuple) and address[0] == '127.0.0.1':\n"
            "            return super().bind((address[0], 0))\n"
            "        return super().bind(address)\n"
            "socket.socket = FixtureSocket\n"
        )
        self.env["PYTHONPATH"] = str(python_fixture)
        node = bin_dir / "node"
        node.write_text("#!/bin/sh\nprintf 'v24.24.0\\n'\n")
        node.chmod(0o700)
        self.env["BTHWANI_NODE"] = str(node)
        docker = bin_dir / "docker"
        docker.write_text("""#!/bin/sh
printf 'docker %s\\n' "$*" >> "$LIVE_TEST_LOG"
case "$*" in
 *'ps --status running --services') printf 'db\\nidentity\\n'; exit 0 ;;
 *' ps') exit 0 ;;
 *) exit 99 ;;
esac
""")
        docker.chmod(0o700)
        systemctl = bin_dir / "systemctl"
        systemctl.write_text("""#!/bin/sh
printf 'systemctl %s\\n' "$*" >> "$LIVE_TEST_LOG"
[ "$1" = "--user" ] && [ "$2" = "is-active" ] && [ "$3" = "--quiet" ] || exit 99
case "$4" in
 *-api.service|*-gateway.service|*-"$LIVE_TEST_ROLE".service|*-merchant.service|*-customer.service|*-operator.service) exit 0 ;;
 *) exit 3 ;;
esac
""")
        systemctl.chmod(0o700)
        base = self.home / ".local/state/bthwani" / (hashlib.sha256(bytes(self.root)).hexdigest()[:12] + "-development")
        base.mkdir(parents=True)
        migration = self.root / "backend/database/migrations/00001_fixture.sql"
        migration.parent.mkdir(parents=True)
        migration.write_text("-- +goose Up\nSELECT 1;\n")
        manifest = self.root / "infra/dev/migrations.sha256"
        manifest.write_text(hashlib.sha256(migration.read_bytes()).hexdigest() + "  database/migrations/00001_fixture.sql\n")
        return base, migration, manifest, log

    def assert_discovery_only(self, base, log):
        commands = log.read_text().splitlines()
        self.assertTrue(any(x.startswith("docker ") for x in commands))
        self.assertTrue(any(x.startswith("systemctl ") for x in commands))
        for command in commands:
            self.assertTrue(command.startswith("systemctl --user is-active --quiet ") or command.endswith("ps --status running --services"), command)
        self.assertFalse((base / "local.json").exists())
        self.assertFalse((base / "installed").exists())

    def test_dependency_install_uses_cache_first_and_records_only_success(self):
        base, _, _, _ = self.prepare_running_fixture("operator")
        with patch.dict(os.environ, self.env), patch.object(sys, "path", [
            str(self.root / "infra/dev"), *sys.path
        ]), patch.object(sys, "argv", ["live.py", "status", "api", "--profile", "fixture"]):
            previous_cwd = os.getcwd()
            try:
                os.chdir(self.root)
                namespace = runpy.run_path(str(ROOT / "infra/dev/live.py"))
            finally:
                os.chdir(previous_cwd)

        state = base.with_name(base.name.removesuffix("-development") + "-fixture")
        calls = []
        def stop_after_install():
            raise StopIteration
        globals_ = namespace["ensure_shared"].__globals__
        globals_.update({
            "state": state,
            "env": {"PATH": "", "BTHWANI_CACHE": str(self.home / "cache"),
                    "BTHWANI_NODE": "/node", "BTHWANI_GO": "/go", "BTHWANI_PNPM": "/pnpm"},
            "check_schema": lambda *args: b"schema",
            "install_fingerprint": lambda root: b"fingerprint",
            "active": lambda name: False,
            "run": lambda *args, **kwargs: calls.append((args, kwargs)),
            "config": stop_after_install,
        })
        with self.assertRaises(StopIteration):
            namespace["ensure_shared"](["operator"], set())
        command, options = calls[0]
        self.assertEqual(command[:2], ("/pnpm", "install"))
        for flag in ("--prefer-offline", "--frozen-lockfile", "--ignore-scripts",
                     "--strict-peer-dependencies"):
            self.assertIn(flag, command)
        self.assertNotIn("--offline", command)
        self.assertEqual(options["env"]["XDG_CACHE_HOME"], str(self.home / "cache/npm-cache"))
        self.assertEqual((state / "installed").read_bytes(), b"fingerprint")

        (state / "installed").unlink()
        def fail_install(*args, **kwargs):
            raise subprocess.CalledProcessError(1, args)
        globals_["run"] = fail_install
        with self.assertRaises(subprocess.CalledProcessError):
            namespace["ensure_shared"](["operator"], set())
        self.assertFalse((state / "installed").exists())

    def test_running_role_does_not_trigger_single_metro_restriction(self):
        base, migration, manifest, log = self.prepare_running_fixture("merchant")
        result = self.run_up()
        self.assertNotIn("Metro is serving merchant", result.stderr)
        self.assertNotIn("Run ./dev live stop merchant", result.stderr)
        self.assertTrue(any("gateway.service" in line for line in log.read_text().splitlines()))

    def test_changed_applied_history_blocks_before_stopping_api(self):
        base, migration, manifest, log = self.prepare_running_fixture("captain")
        applied = base / "applied"
        previous = b"previous accepted history\n"
        applied.write_bytes(previous)
        result = self.run_up()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Applied migration history changed", result.stderr)
        self.assertIn("./dev live reset --profile development", result.stderr)
        self.assertEqual(applied.read_bytes(), previous)
        self.assert_discovery_only(base, log)

    def test_migration_edit_refreshes_manifest_and_allows_local_reset(self):
        base, migration, manifest, log = self.prepare_running_fixture("captain")
        applied = base / "applied"
        previous = manifest.read_bytes()
        applied.write_bytes(previous)
        migration.write_text("-- +goose Up\nSELECT 2;\n")
        result = self.run_up()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Applied migration history changed", result.stderr)
        self.assertIn("./dev live reset --profile development", result.stderr)
        self.assertEqual(manifest.read_text(), hashlib.sha256(migration.read_bytes()).hexdigest()
                         + "  database/migrations/00001_fixture.sql\n")
        self.assertEqual(applied.read_bytes(), previous)
        self.assert_discovery_only(base, log)

    def test_node_execution_failure_is_reported_before_startup(self):
        node = self.home / "explicit/node"
        node.parent.mkdir()
        node.write_text("#!/bin/sh\nexit 1\n")
        node.chmod(0o700)
        self.env["BTHWANI_NODE"] = str(node)
        result = self.run_up()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Cannot execute BTHWANI_NODE", result.stderr)
        self.assertNotIn("Traceback", result.stderr)

    def test_active_unready_service_is_stopped_before_relaunch(self):
        base, migration, manifest, log = self.prepare_running_fixture("captain")
        with patch.dict(os.environ, self.env), patch.object(sys, "path", [
            str(self.root / "infra/dev"), *sys.path
        ]), patch.object(sys, "argv", ["live.py", "status", "api", "--profile", "fixture"]):
            previous_cwd = os.getcwd()
            try:
                os.chdir(self.root)
                namespace = runpy.run_path(str(ROOT / "infra/dev/live.py"))
            finally:
                os.chdir(previous_cwd)

        state = base.with_name(base.name.removesuffix("-development") + "-fixture")
        state.mkdir(parents=True, exist_ok=True)
        calls = []
        namespace["start"].__globals__.update({
            "state": state,
            "services": {**namespace["services"], "api": (0, "/", 200)},
            "active": lambda name: True,
            "ready": lambda *endpoint: False,
            "unit": lambda name: "fixture-api.service",
            "run": lambda *args, **kwargs: calls.append((args, kwargs)),
            "wait": lambda *endpoint: calls.append(("wait", endpoint)),
        })
        namespace["start"]("api", self.root, ["api-command"], {})

        self.assertEqual(calls[0][0], ("systemctl", "--user", "stop", "fixture-api.service"))
        self.assertEqual(calls[1][0][:5], (
            "systemd-run", "--user", "--collect", "--unit", "fixture-api.service"
        ))
        self.assertEqual(calls[2], ("wait", (0, "/", 200)))

    def test_multi_role_up_expands_roles_and_all(self):
        self.env["BTHWANI_NODE"] = str(self.home / "missing/node")
        for args_list in (["customer", "merchant"], ["all"]):
            result = subprocess.run(
                [sys.executable, str(self.root / "dev"), "live", "up", *args_list],
                cwd=self.root, env=self.env, capture_output=True, text=True, timeout=10)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("Qualified Node v24.24.0 not found", result.stderr)

    def test_stop_single_role_keeps_shared_gateway(self):
        bin_dir = self.home / "empty-bin"
        bin_dir.mkdir()
        log = self.home / "systemctl.log"
        systemctl = bin_dir / "systemctl"
        systemctl.write_text("#!/bin/sh\nprintf '%s\\n' \"$*\" >> \"$LIVE_TEST_LOG\"\nexit 0\n")
        systemctl.chmod(0o700)
        docker = bin_dir / "docker"
        docker.write_text("#!/bin/sh\nprintf 'docker %s\\n' \"$*\" >> \"$LIVE_TEST_LOG\"\nexit 0\n")
        docker.chmod(0o700)
        self.env["LIVE_TEST_LOG"] = str(log)
        result = subprocess.run(
            [sys.executable, str(self.root / "dev"), "live", "stop", "captain"],
            cwd=self.root, env=self.env, capture_output=True, text=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr)
        lines = log.read_text().splitlines()
        self.assertTrue(any("-captain.service" in line for line in lines))
        self.assertFalse(any("-gateway.service" in line for line in lines))
        self.assertFalse(any(line.startswith("docker ") for line in lines))

    def test_start_rolls_back_launched_unit_when_wait_fails(self):
        base, migration, manifest, log = self.prepare_running_fixture("captain")
        with patch.dict(os.environ, self.env), patch.object(sys, "path", [
            str(self.root / "infra/dev"), *sys.path
        ]), patch.object(sys, "argv", ["live.py", "status", "api", "--profile", "fixture"]):
            previous_cwd = os.getcwd()
            try:
                os.chdir(self.root)
                namespace = runpy.run_path(str(ROOT / "infra/dev/live.py"))
            finally:
                os.chdir(previous_cwd)

        state = base.with_name(base.name.removesuffix("-development") + "-fixture")
        state.mkdir(parents=True, exist_ok=True)
        calls = []
        active_state = {"val": False}
        def fake_run(*args, **kwargs):
            calls.append(("run", args))
            if args[0] == "systemd-run":
                active_state["val"] = True
        def fake_sp_run(args, **kwargs):
            calls.append(("sp.run", tuple(args)))
            return subprocess.CompletedProcess(args, 1 if "is-failed" in args else 0)
        def fake_wait(*endpoint):
            raise SystemExit("readiness failed")
        namespace["start"].__globals__.update({
            "state": state,
            "services": {**namespace["services"], "api": (0, "/", 200)},
            "active": lambda name: active_state["val"],
            "ready": lambda *endpoint: False,
            "unit": lambda name: "fixture-api.service",
            "run": fake_run,
            "wait": fake_wait,
        })
        with patch.object(namespace["sp"], "run", side_effect=fake_sp_run):
            with self.assertRaises(SystemExit):
                namespace["start"]("api", self.root, ["api-command"], {})
        self.assertTrue(any(c == ("sp.run", ("systemctl", "--user", "stop", "fixture-api.service")) for c in calls))
