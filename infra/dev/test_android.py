import contextlib
import io
from pathlib import Path
import subprocess
import unittest
from unittest.mock import patch

from android import connect

ROOT = Path(__file__).resolve().parents[2]
APPS = {name: {"ui_port": 61100 + index}
        for index, name in enumerate(("customer", "merchant", "captain"))}


class AndroidTests(unittest.TestCase):
    def test_forwards_and_opens_clients_with_customer_last(self):
        calls = []
        def adb(args, **kwargs):
            calls.append(args)
            output = "List of devices attached\nphone\tdevice\n" if args[1:] == ["devices"] else ""
            if "path" in args:
                output = "package:/data/app/base.apk"
            return subprocess.CompletedProcess(args, 0, output, "")
        with patch("android.shutil.which", return_value="adb"), patch("android.subprocess.run", side_effect=adb):
            connect(ROOT, ["customer", "merchant", "captain", "operator"], APPS, [60282, 60281])
        forwards = [c[-1] for c in calls if "reverse" in c]
        self.assertEqual(set(forwards), {f"tcp:{p}" for p in (61100, 61101, 61102, 60282, 60281)})
        launches = [c for c in calls if "start" in c]
        self.assertEqual(len(launches), 3)
        self.assertEqual(launches[-1][-1], "com.bthwani.customer.dev")
        self.assertIn("61100", launches[-1][launches[-1].index("-d") + 1])

    def test_no_device_does_not_fail_web_startup(self):
        with patch("android.shutil.which", return_value="adb"), patch("android.subprocess.run",
                return_value=subprocess.CompletedProcess([], 0, "List of devices attached\n", "")) as run:
            with contextlib.redirect_stdout(io.StringIO()) as output:
                connect(ROOT, ["customer"], APPS, [60282, 60281])
        self.assertEqual(run.call_count, 1)
        self.assertIn("no authorized device", output.getvalue())
