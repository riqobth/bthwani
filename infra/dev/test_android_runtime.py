import importlib.util
from pathlib import Path
import unittest

spec = importlib.util.spec_from_file_location("android_runtime", Path(__file__).with_name("check-android-runtime.py"))
runtime = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runtime)


class RuntimeTests(unittest.TestCase):
    def test_reports_only_native_module_names(self):
        log = """Error: Cannot find native module 'ExpoLocation'
        Error: Cannot find native module 'ExpoLocation'
        Error: Cannot find native module "ExpoLocalization"
        private unrelated log content"""
        self.assertEqual(runtime.missing_modules(log), ["ExpoLocalization", "ExpoLocation"])

    def test_unrelated_errors_are_not_reported_as_missing_modules(self):
        self.assertEqual(runtime.missing_modules("Error: network unavailable"), [])
