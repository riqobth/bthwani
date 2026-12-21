import importlib.util
from pathlib import Path
import unittest
from unittest.mock import Mock, patch

spec = importlib.util.spec_from_file_location("android_journey", Path(__file__).with_name("android-journey.py"))
journey = importlib.util.module_from_spec(spec)
spec.loader.exec_module(journey)


class AndroidJourneyTests(unittest.TestCase):
    def test_missing_native_module_is_reported_only_for_expected_app(self):
        nodes = [{"package": "app", "text": "Uncaught Error"},
                 {"package": "app", "text": "Cannot find native module 'ExpoCrypto'"}]
        self.assertEqual(journey.missing_native_module(nodes, "app"), "ExpoCrypto")
        self.assertIsNone(journey.missing_native_module(nodes, "other"))
        self.assertIsNone(journey.missing_native_module(nodes[1:], "app"))

    def test_native_error_blocks_before_navigation(self):
        device = journey.Device("fixture")
        device.package = "app"
        device.adb = Mock(side_effect=[
            "topResumedActivity=ActivityRecord{app/.Main}",
            """<?xml version="1.0"?><hierarchy><node package="app" text="Uncaught Error"/><node package="app" text="Cannot find native module 'ExpoCrypto'"/></hierarchy>""",
        ])
        with self.assertRaisesRegex(RuntimeError, "missing native module ExpoCrypto"):
            device.tap("المهمة")
        self.assertEqual(device.adb.call_count, 2)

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

    def test_swipe_uses_effective_display_size(self):
        device = journey.Device("fixture")
        device.adb = Mock(return_value="Physical size: 1440x3120\nOverride size: 1080x2340\n")
        self.assertTrue(device.swipe_up())
        self.assertEqual(device.adb.call_args.args,
                         ("shell", "input", "swipe", "54", "1521", "54", "702", "450"))

    def test_swipe_falls_back_to_valid_physical_size(self):
        device = journey.Device("fixture")
        device.adb = Mock(return_value="Physical size: 1080x2340\nOverride size: 0x999\n")
        self.assertTrue(device.swipe_up())
        self.assertEqual(device.adb.call_args.args,
                         ("shell", "input", "swipe", "54", "1521", "54", "702", "450"))

    def test_swipe_refuses_unusable_sizes_without_sending_input(self):
        device = journey.Device("fixture")
        device.adb = Mock(return_value=f"Physical size: {'9' * 20000}x2340\nUnknown size: 1080x2340")
        self.assertFalse(device.swipe_up())
        device.adb.assert_called_once_with("shell", "wm", "size")

    @patch.object(journey.time, "sleep")
    def test_locate_waits_for_target_after_bounded_scroll(self, sleep):
        device = journey.Device("fixture")
        device.package = "app"
        device.nodes = Mock(side_effect=[[], [{"package": "app", "text": "target",
                                              "clickable": "true", "bounds": "[10,20][30,40]"}]])
        device.swipe_up = Mock(return_value=True)
        self.assertEqual(device.locate("target", clickable=True, scroll=True), (20, 30))
        device.swipe_up.assert_called_once_with()
        sleep.assert_called_once_with(1)

    @patch.object(journey.time, "sleep")
    def test_price_requires_two_decimals_from_the_expected_app(self, sleep):
        device = journey.Device("fixture")
        device.package = "app"
        device.nodes = Mock(side_effect=[
            [{"package": "other", "text": "1,250.00 YER"}, {"package": "app", "text": "1250 YER"}],
            [{"package": "app", "text": "1,250.00 YER"}],
        ])
        device.swipe_up = Mock(return_value=True)
        device.price()
        device.swipe_up.assert_called_once_with()
        sleep.assert_called_once_with(1)

    def test_discovery_stops_when_display_size_is_unavailable(self):
        device = journey.Device("fixture")
        device.nodes = Mock(return_value=[])
        device.swipe_up = Mock(return_value=False)
        with self.assertRaisesRegex(RuntimeError, "display size unavailable"):
            device.locate("target", scroll=True)
        with self.assertRaisesRegex(RuntimeError, "No two-decimal YER price"):
            device.price()

    def test_search_clears_even_when_result_check_fails(self):
        device = journey.Device("fixture")
        device.tap = Mock()
        device.adb = Mock()
        device.locate = Mock(side_effect=RuntimeError("missing result"))
        with self.assertRaisesRegex(RuntimeError, "missing result"):
            device.search("field", "empty", "clear")
        self.assertEqual([call.args[0] for call in device.tap.call_args_list], ["field", "clear"])

    def test_customer_services_return_to_market_after_each_read(self):
        device = Mock()
        journey.verify_customer_services(device)
        self.assertEqual([call.args[0] for call in device.tap.call_args_list],
                         ["الرئيسية", "توصيل الطرود", "الرئيسية", "نقل الركاب", "الرئيسية"])
        self.assertEqual([call.args[0] for call in device.locate.call_args_list],
                         ["خدمة الطرود", "طلبات الطرود السابقة", "نقل الركاب", "سجل الرحلات"])

    def test_customer_service_history_search_reads_requested_records(self):
        device = Mock()
        journey.verify_customer_services(device, [12, 34])
        self.assertIn("طرد #12", [call.args[0] for call in device.locate.call_args_list])
        self.assertIn("رحلة #34", [call.args[0] for call in device.locate.call_args_list])
        self.assertEqual([call.args for call in device.adb.call_args_list],
                         [("shell", "input", "text", "12"), ("shell", "input", "keyevent", "4"),
                          ("shell", "input", "text", "34"), ("shell", "input", "keyevent", "4")])

    def test_customer_services_return_after_failed_read(self):
        device = Mock()
        device.locate.side_effect = RuntimeError("unavailable")
        with self.assertRaisesRegex(RuntimeError, "unavailable"):
            journey.verify_customer_services(device)
        self.assertEqual(device.tap.call_args.args[0], "الرئيسية")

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
        self.assertEqual([call.args[0] for call in device.tap.call_args_list], ["نظرة عامة", "الحساب", "إغلاق", "المنتجات والمخزون"])
        self.assertEqual(device.price.call_count, 2)
        device.search.assert_called_once_with("البحث في الكتالوج", "لا توجد نتائج مطابقة للبحث.", "مسح البحث")
        device.reset_mock()
        device.nodes = Mock(return_value=[{"package": journey.PACKAGES["captain"], "text": "المزيد",
                                          "bounds": "[0,0][10,10]", "clickable": "true"}])
        journey.journey(device, "captain")
        self.assertEqual([call.args[0] for call in device.tap.call_args_list], ["المهمة", "المزيد", "سجل المهام", "العودة إلى المهمة"])
        device.reset_mock()
        device.nodes.return_value = [{"package": journey.PACKAGES["captain"], "text": "سجل المهام",
                                      "bounds": "[0,0][10,10]", "clickable": "true"}]
        journey.journey(device, "captain")
        self.assertEqual([call.args[0] for call in device.tap.call_args_list], ["المهمة", "سجل المهام", "العودة إلى المهمة"])
