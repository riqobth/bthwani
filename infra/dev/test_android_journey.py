import importlib.util
from pathlib import Path
import unittest
from unittest.mock import Mock

spec = importlib.util.spec_from_file_location("android_journey", Path(__file__).with_name("android-journey.py"))
journey = importlib.util.module_from_spec(spec)
spec.loader.exec_module(journey)


class AndroidJourneyTests(unittest.TestCase):
    def test_hierarchy_and_bounds(self):
        xml = '<?xml version="1.0"?><hierarchy><node package="app" text="test" clickable="true" bounds="[10,20][50,80]"/></hierarchy>'
        nodes = journey.hierarchy("noise\n" + xml + "\ncomplete")
        self.assertEqual(journey.find(nodes, "test", "app", True), (30, 50))
        self.assertIsNone(journey.find(nodes, "test", "other", True))
        self.assertIsNone(journey.bounds("[0,0][0,20]"))
        with self.assertRaises(RuntimeError):
            journey.hierarchy("device offline")

    def test_non_clickable_control_is_not_tapped(self):
        nodes = [{"package": "app", "text": "test", "bounds": "[0,0][10,10]", "clickable": "false"}]
        self.assertIsNone(journey.find(nodes, "test", "app", True))

    def test_missing_session_blocks_before_input(self):
        device = journey.Device("fixture")
        device.package = "app"
        device.nodes = Mock(return_value=[{"package": "app", "text": "البريد الإلكتروني", "bounds": "[0,0][10,10]"}])
        device.adb = Mock()
        with self.assertRaisesRegex(RuntimeError, "session missing"):
            device.tap("الرئيسية")
        device.adb.assert_not_called()

    def test_foreground_guard_rejects_other_apps_before_hierarchy(self):
        device = journey.Device("fixture")
        device.package = "app"
        device.adb = Mock(return_value="topResumedActivity=ActivityRecord{other/.Main}")
        with self.assertRaisesRegex(RuntimeError, "not foreground"):
            device.nodes()
        device.adb.assert_called_once_with("shell", "dumpsys", "activity", "activities")

    def test_search_clears_even_when_result_check_fails(self):
        device = journey.Device("fixture")
        device.tap = Mock()
        device.adb = Mock()
        device.locate = Mock(side_effect=RuntimeError("missing result"))
        with self.assertRaisesRegex(RuntimeError, "missing result"):
            device.search("field", "empty", "clear")
        self.assertEqual([call.args[0] for call in device.tap.call_args_list], ["field", "clear"])

    def test_directions_confirmation_cancels_without_sharing(self):
        device = Mock()
        journey.verify_directions_confirmation(device, "delivery")
        self.assertEqual([call.args[0] for call in device.tap.call_args_list],
                         ["الاتجاهات إلى نقطة التسليم", "إلغاء"])
        self.assertEqual(device.package, journey.PACKAGES["captain"])

    def test_directions_cancels_when_confirmation_check_fails(self):
        device = Mock()
        device.locate.side_effect = RuntimeError("missing confirmation")
        with self.assertRaisesRegex(RuntimeError, "missing confirmation"):
            journey.verify_directions_confirmation(device, "pickup")
        self.assertEqual(device.tap.call_args.args[0], "إلغاء")

    def test_journeys_only_use_read_navigation(self):
        device = Mock()
        journey.journey(device, "merchant")
        self.assertEqual([call.args[0] for call in device.tap.call_args_list], ["نظرة عامة", "المنتجات والمخزون"])
        self.assertEqual(device.price.call_count, 2)
        device.search.assert_called_once_with("البحث في الكتالوج", "لا توجد نتائج مطابقة للبحث.", "مسح البحث")
        device.reset_mock()
        journey.journey(device, "captain")
        self.assertEqual([call.args[0] for call in device.tap.call_args_list], ["المهمة", "سجل المهام", "المهمة"])
