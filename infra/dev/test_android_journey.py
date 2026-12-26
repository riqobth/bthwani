import importlib.util
from pathlib import Path
import unittest
from unittest.mock import Mock, call, patch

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
        device.foreground = Mock(return_value="topResumedActivity=ActivityRecord{app/.Main}")
        device.accessibility_xml = Mock(return_value="""<?xml version="1.0"?><hierarchy><node package="app" text="Uncaught Error"/><node package="app" text="Cannot find native module 'ExpoCrypto'"/></hierarchy>""")
        device.tap_point = Mock()
        with self.assertRaisesRegex(RuntimeError, "missing native module ExpoCrypto"):
            device.tap("المهمة")
        device.foreground.assert_called_once_with()
        device.accessibility_xml.assert_called_once_with()
        device.tap_point.assert_not_called()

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
        device.tap_point = Mock()
        with self.assertRaisesRegex(RuntimeError, "session missing"):
            device.tap("الرئيسية")
        device.tap_point.assert_not_called()

    def test_foreground_guard_rejects_other_apps_before_hierarchy(self):
        device = journey.Device("fixture")
        device.package = "app"
        device.foreground = Mock(return_value="topResumedActivity=ActivityRecord{other/.Main}")
        device.accessibility_xml = Mock()
        with self.assertRaisesRegex(RuntimeError, "not foreground"):
            device.nodes()
        device.foreground.assert_called_once_with()
        device.accessibility_xml.assert_not_called()

    def test_foreground_guard_recognizes_android_16_and_prefers_top_activity(self):
        device = journey.Device("fixture")
        device.package = "com.bthwani.customer.dev"
        device.foreground = Mock(return_value="  ResumedActivity: ActivityRecord{abc u0 com.bthwani.customer.dev/.Main t4}")
        device.accessibility_xml = Mock(return_value='<?xml version="1.0"?><hierarchy></hierarchy>')
        self.assertEqual(device.nodes(), [])
        device.foreground = Mock(return_value=(
            "topResumedActivity=ActivityRecord{abc u0 other/.Main}\n"
            "  ResumedActivity: ActivityRecord{def u0 com.bthwani.customer.dev/.Main}"))
        with self.assertRaisesRegex(RuntimeError, "not foreground"):
            device.nodes()

    def test_swipe_uses_effective_display_size(self):
        device = journey.Device("fixture")
        device.display_size = Mock(return_value="Physical size: 1440x3120\nOverride size: 1080x2340\n")
        device.swipe = Mock()
        self.assertTrue(device.swipe_up())
        device.swipe.assert_called_once_with(1080, 2340)

    def test_swipe_falls_back_to_valid_physical_size(self):
        device = journey.Device("fixture")
        device.display_size = Mock(return_value="Physical size: 1080x2340\nOverride size: 0x999\n")
        device.swipe = Mock()
        self.assertTrue(device.swipe_up())
        device.swipe.assert_called_once_with(1080, 2340)

    def test_swipe_refuses_unusable_sizes_without_sending_input(self):
        device = journey.Device("fixture")
        device.display_size = Mock(return_value=f"Physical size: {'9' * 20000}x2340\nUnknown size: 1080x2340")
        device.swipe = Mock()
        self.assertFalse(device.swipe_up())
        device.swipe.assert_not_called()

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
        device.enter_smoke_search = Mock()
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
        self.assertEqual(device.enter_history_id.call_args_list, [call(12), call(34)])

    @patch.object(journey.subprocess, "run")
    def test_command_boundary_accepts_only_valid_device_and_typed_values(self, run):
        run.return_value = Mock(returncode=0, stdout="")
        for serial in ("", "invalid serial", 7):
            with self.assertRaisesRegex(RuntimeError, "Invalid Android device serial"):
                journey.Device(serial)
        device = journey.Device("[::1]:5555")
        for value in ("12", True, 0, journey.MAX_RECORD_ID + 1):
            with self.assertRaisesRegex(RuntimeError, "Invalid history record"):
                device.enter_history_id(value)
        with self.assertRaisesRegex(RuntimeError, "tap coordinates"):
            device.tap_point(-1, 5)
        with self.assertRaisesRegex(RuntimeError, "display size"):
            device.swipe(0, 300)
        run.assert_not_called()
        device.enter_history_id(12)
        self.assertEqual([entry.args[0] for entry in run.call_args_list], [
            ["adb", "-s", "[::1]:5555", "shell", "input", "text", "12"],
            ["adb", "-s", "[::1]:5555", "shell", "input", "keyevent", "4"],
        ])
        device.swipe(1080, 2340)
        self.assertEqual(run.call_args.args[0],
                         ["adb", "-s", "[::1]:5555", "shell", "input", "swipe", "54", "1521", "54", "702", "450"])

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
        journey.journey(device, "customer")
        self.assertEqual([call.args[0] for call in device.tap.call_args_list],
                         ["الرئيسية", "المتاجر", "تحديث المتاجر", "تصفّح المتجر", "الرئيسية", "السلة", "الرئيسية"])
        device.locate.assert_any_call("سلتي")
        self.assertEqual([entry[0] for entry in device.method_calls
                          if entry[0] in ("search", "price")], ["price", "search", "price"])

        device = Mock()
        journey.journey(device, "merchant")
        self.assertEqual([call.args[0] for call in device.tap.call_args_list], ["نظرة عامة", "الحساب", "إغلاق", "المنتجات والمخزون"])
        self.assertEqual([entry[0] for entry in device.method_calls
                          if entry[0] in ("search", "price")], ["search", "price"])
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
