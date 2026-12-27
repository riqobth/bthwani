import contextlib
import io
import json
import tempfile
from pathlib import Path
import subprocess
import unittest
from unittest.mock import patch

from android import connect, forward_ports, valid_serial, watch

ROOT = Path(__file__).resolve().parents[2]
APPS = {name: {"ui_port": 61100 + index}
        for index, name in enumerate(("customer", "merchant", "captain"))}


class AndroidTests(unittest.TestCase):
    def test_native_launcher_reopens_the_role_metro(self):
        for role, app in APPS.items():
            config = json.loads((ROOT / "apps" / role / "app.json").read_text())["expo"]
            plugin = next(p[1] for p in config["plugins"] if isinstance(p, list) and p[0] == "expo-dev-client")
            with self.subTest(role=role):
                self.assertEqual(plugin["launchMode"], "most-recent")
                self.assertEqual(plugin["android"]["defaultLaunchURL"], f"http://127.0.0.1:{app['ui_port']}")

    def test_forwarding_restores_missing_ports_without_rebinding_others(self):
        responses = [
            subprocess.CompletedProcess([], 0, "host-1 tcp:61100 tcp:61100\n", ""),
            subprocess.CompletedProcess([], 0, "", ""),
        ]
        with patch("android.subprocess.run", side_effect=responses) as run:
            self.assertTrue(forward_ports("adb", "phone", [61100, 61101], {}))
        self.assertEqual(run.call_args.args[0],
                         ["adb", "-s", "phone", "reverse", "--no-rebind", "tcp:61101", "tcp:61101"])
        with patch("android.subprocess.run", return_value=subprocess.CompletedProcess(
                [], 0, "host-1 tcp:61100 tcp:9999\n", "")) as run:
            with self.assertRaises(RuntimeError):
                forward_ports("adb", "phone", [61100], {})
            self.assertEqual(run.call_count, 1)

    def test_bridge_rechecks_after_reconnection(self):
        with patch("android.shutil.which", return_value="adb"), \
                patch("android.authorized_devices", side_effect=[[], ["phone"]]), \
                patch("android.forward_ports", return_value=True) as forward, \
                patch("android.time.sleep", side_effect=[None, KeyboardInterrupt]):
            with self.assertRaises(KeyboardInterrupt):
                watch([61100, 60282])
        forward.assert_called_once()
        self.assertEqual(forward.call_args.args[:3], ("adb", "phone", [61100, 60282]))

    def test_forwards_all_ports_and_requests_each_mobile_client(self):
        calls = []
        def adb(args, **kwargs):
            calls.append(args)
            output = "List of devices attached\nphone\tdevice\n" if args[1:] == ["devices"] else ""
            if "path" in args:
                output = "package:/data/app/base.apk"
            return subprocess.CompletedProcess(args, 0, output, "")
        with patch("android.shutil.which", return_value="adb"), patch("android.subprocess.run", side_effect=adb):
            connect(ROOT, ["customer", "merchant", "captain", "operator"], APPS, [60282, 60281])
        forwards = [c[-1] for c in calls if "reverse" in c and "--list" not in c]
        self.assertEqual(set(forwards), {f"tcp:{p}" for p in (61100, 61101, 61102, 60282, 60281)})
        launches = [c for c in calls if "start" in c]
        self.assertEqual([c[-1] for c in launches],
                         ["com.bthwani.captain.dev", "com.bthwani.merchant.dev", "com.bthwani.customer.dev"])
        self.assertEqual(launches[-1][-1], "com.bthwani.customer.dev")
        self.assertIn("61100", launches[-1][launches[-1].index("-d") + 1])
        self.assertIn("61101", launches[1][launches[1].index("-d") + 1])
        self.assertIn("61102", launches[0][launches[0].index("-d") + 1])

    def test_same_phone_over_multiple_transports_is_connected_once(self):
        calls = []
        def adb(args, **kwargs):
            calls.append(args)
            output = ""
            if args[1:] == ["devices"]:
                output = "List of devices attached\nphone\tdevice\n192.168.1.2:1234\tdevice\nadb-phone._adb-tls-connect._tcp\tdevice\n"
            elif "getprop" in args:
                output = "phone\n"
            elif "path" in args:
                output = "package:/data/app/base.apk"
            return subprocess.CompletedProcess(args, 0, output, "")
        with patch("android.shutil.which", return_value="adb"), patch("android.subprocess.run", side_effect=adb):
            connect(ROOT, ["customer", "merchant", "captain"], APPS, [60282, 60281])
        launches = [c for c in calls if "start" in c]
        self.assertEqual(len(launches), 3)
        self.assertTrue(all(c[2] == "phone" for c in launches))
        self.assertEqual(len([c for c in calls if "reverse" in c and "--list" not in c]), 5)

    def test_selected_merchant_opens_merchant(self):
        calls = []
        def adb(args, **kwargs):
            calls.append(args)
            output = "List of devices attached\nphone\tdevice\n" if args[1:] == ["devices"] else ""
            if "path" in args:
                output = "package:/data/app/base.apk"
            return subprocess.CompletedProcess(args, 0, output, "")
        with patch("android.shutil.which", return_value="adb"), patch("android.subprocess.run", side_effect=adb):
            connect(ROOT, ["merchant"], APPS, [60282, 60281])
        self.assertEqual([c[-1] for c in calls if "start" in c], ["com.bthwani.merchant.dev"])

    def test_failed_launch_does_not_skip_other_clients(self):
        calls = []
        def adb(args, **kwargs):
            calls.append(args)
            output = "List of devices attached\nphone\tdevice\n" if args[1:] == ["devices"] else ""
            if "path" in args:
                output = "package:/data/app/base.apk"
            if "start" in args and args[-1] == "com.bthwani.captain.dev":
                raise subprocess.TimeoutExpired(args, 15)
            return subprocess.CompletedProcess(args, 0, output, "")
        with patch("android.shutil.which", return_value="adb"), patch("android.subprocess.run", side_effect=adb):
            connect(ROOT, ["customer", "merchant", "captain"], APPS, [60282, 60281])
        self.assertEqual([c[-1] for c in calls if "start" in c],
                         ["com.bthwani.captain.dev", "com.bthwani.merchant.dev", "com.bthwani.customer.dev"])

    def test_no_device_does_not_fail_web_startup(self):
        with patch("android.shutil.which", return_value="adb"), patch("android.subprocess.run",
                return_value=subprocess.CompletedProcess([], 0, "List of devices attached\n", "")) as run:
            with contextlib.redirect_stdout(io.StringIO()) as output:
                connect(ROOT, ["customer"], APPS, [60282, 60281])
        self.assertEqual(run.call_count, 1)
        self.assertIn("no authorized device", output.getvalue())

    def test_rejects_untrusted_serial_before_targeted_adb_commands(self):
        inventory = "List of devices attached\n--hostile\tdevice\nphone;id\tdevice\n"
        with patch("android.shutil.which", return_value="adb"), patch("android.subprocess.run",
                return_value=subprocess.CompletedProcess([], 0, inventory, "")) as run:
            connect(ROOT, ["customer"], APPS, [60282])
        self.assertEqual(run.call_count, 1)
        self.assertEqual(run.call_args.args[0], ["adb", "devices"])

    def test_rejects_invalid_role_and_ports_before_adb(self):
        for roles, ports in [(["../customer"], [60282]), (["customer"], ["1;id"]),
                             (["customer"], [0]), (["customer"], [65536]), (["customer"], [True])]:
            with self.subTest(roles=roles, ports=ports), patch("android.shutil.which", return_value="adb"), patch("android.subprocess.run") as run:
                connect(ROOT, roles, APPS, ports)
                run.assert_not_called()

    def test_rejects_untrusted_package_and_scheme_before_shell_launch(self):
        for package, scheme in [("com.example;id", "bthwani"), ("--help", "bthwani"),
                                ("com.example.dev", "bthwani;id"), (123, "bthwani"), ("com.example.dev", None)]:
            with self.subTest(package=package, scheme=scheme), tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                config = root / "apps/customer/app.json"
                config.parent.mkdir(parents=True)
                config.write_text(json.dumps({"expo": {"android": {"package": package}, "scheme": scheme}}))
                calls = []
                def adb(args, **kwargs):
                    calls.append(args)
                    output = "List of devices attached\nphone\tdevice\n" if args[1:] == ["devices"] else ""
                    return subprocess.CompletedProcess(args, 0, output, "")
                with patch("android.shutil.which", return_value="adb"), patch("android.subprocess.run", side_effect=adb):
                    connect(root, ["customer"], APPS, [60282])
                self.assertEqual(calls, [])

    def test_serial_validation_preserves_native_transport_shapes(self):
        for serial in ("R5CX14S4PZW", "emulator-5554", "192.168.1.2:1234",
                       "adb-phone._adb-tls-connect._tcp", "[2001:db8::1]:5555"):
            self.assertTrue(valid_serial(serial), serial)
        for serial in ("--hostile", "phone;id", "[bad]:5555", "[::1]:0", "[::1]:65536"):
            self.assertFalse(valid_serial(serial), serial)
