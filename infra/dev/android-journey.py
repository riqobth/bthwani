"""Read-only Android smoke journeys for the local synthetic preview."""
import argparse
import json
from pathlib import Path
import re
import subprocess
import time
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[2]
PACKAGES = {role: json.loads((ROOT / "apps" / role / "app.json").read_text())["expo"]["android"]["package"]
            for role in ("customer", "merchant", "captain")}


def hierarchy(output):
    start, end = output.find("<?xml"), output.rfind("</hierarchy>")
    if start < 0 or end < 0:
        raise RuntimeError("Android accessibility hierarchy unavailable")
    return [node.attrib for node in ET.fromstring(output[start:end + 12]).iter("node")]


def bounds(value):
    match = re.fullmatch(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", value or "")
    if not match:
        return None
    left, top, right, bottom = map(int, match.groups())
    return ((left + right) // 2, (top + bottom) // 2) if right > left and bottom > top else None


def find(nodes, label, package, clickable=False):
    return next((bounds(n.get("bounds")) for n in nodes
                 if n.get("package") == package
                 and label in (n.get("text"), n.get("content-desc"))
                 and (not clickable or n.get("clickable") == "true")
                 and bounds(n.get("bounds")) is not None), None)


def missing_native_module(nodes, package):
    app_text = [text for node in nodes if node.get("package") == package
                for text in (node.get("text", ""), node.get("content-desc", ""))]
    if "Uncaught Error" not in app_text:
        return None
    for text in app_text:
        match = re.search(r"Cannot find native module ['\"]([A-Za-z0-9_.]+)['\"]", text)
        if match:
            return match.group(1)
    return None


class Device:
    def __init__(self, serial):
        self.serial = serial
        self.package = ""

    def adb(self, *args):
        result = subprocess.run(["adb", "-s", self.serial, *args], capture_output=True,
                                text=True, timeout=25)
        if result.returncode:
            raise RuntimeError("ADB command failed")
        return result.stdout

    def nodes(self):
        activity = self.adb("shell", "dumpsys", "activity", "activities")
        resumed = next((line for line in activity.splitlines() if "topResumedActivity=" in line), "")
        if not resumed:
            resumed = next((line for line in activity.splitlines() if "mResumedActivity:" in line), "")
        if not re.search(r"\b" + re.escape(self.package) + r"/", resumed):
            raise RuntimeError("Expected BTHWANI development client is not foreground")
        nodes = hierarchy(self.adb("exec-out", "uiautomator", "dump", "/dev/tty"))
        missing = missing_native_module(nodes, self.package)
        if missing:
            raise RuntimeError(f"Development client missing native module {missing}; rebuild a compatible client")
        if find(nodes, "Continue", self.package) or find(nodes, "Go home", self.package):
            raise RuntimeError("Close the Expo development menu before testing")
        return nodes

    def swipe_up(self):
        sizes = {}
        for line in self.adb("shell", "wm", "size").splitlines():
            label, _, dimensions = line.partition(":")
            if label not in ("Physical size", "Override size"):
                continue
            size = re.fullmatch(r"([0-9]{1,6})x([0-9]{1,6})", dimensions.strip())
            if size:
                width, height = map(int, size.groups())
                if width and height:
                    sizes[label] = width, height
        size = sizes.get("Override size") or sizes.get("Physical size")
        if size is None:
            return False
        width, height = size
        # Start away from centered text fields, which can consume the gesture.
        self.adb("shell", "input", "swipe", str(width // 20), str(height * 65 // 100),
                 str(width // 20), str(height * 30 // 100), "450")
        return True

    def locate(self, label, clickable=False, scroll=False):
        for attempt in range(7):
            nodes = self.nodes()
            if find(nodes, "البريد الإلكتروني", self.package):
                raise RuntimeError("Development session missing; sign in to the synthetic preview")
            point = find(nodes, label, self.package, clickable)
            if point:
                return point
            if scroll and attempt < 6 and not self.swipe_up():
                raise RuntimeError("Android display size unavailable")
            time.sleep(1)
        raise RuntimeError(f"Expected native control unavailable: {label}")

    def tap(self, label, scroll=False):
        x, y = self.locate(label, clickable=True, scroll=scroll)
        self.adb("shell", "input", "tap", str(x), str(y))
        time.sleep(2)

    def price(self):
        for attempt in range(7):
            for n in self.nodes():
                text = n.get("text", "")
                if n.get("package") == self.package and re.search(r"\d[\d,]*\.\d{2} YER\b", text):
                    return
            if attempt < 6 and not self.swipe_up():
                break
            time.sleep(1)
        raise RuntimeError("No two-decimal YER price found in the synthetic Store")

    def search(self, field, empty, clear):
        self.tap(field, scroll=True)
        self.adb("shell", "input", "text", "bthwani-smoke")
        self.adb("shell", "input", "keyevent", "4")
        try:
            self.locate(empty, scroll=True)
        finally:
            self.tap(clear, scroll=True)


def journey(device, role):
    device.package = PACKAGES[role]
    if role == "customer":
        device.tap("الرئيسية")
        device.tap("تصفّح المتجر", scroll=True)
        device.locate("المنتجات المتاحة")
        device.price()
        device.search("البحث في منتجات المتجر", "لا توجد منتجات مطابقة للبحث.", "مسح بحث المنتجات")
        device.price()
    elif role == "merchant":
        device.tap("نظرة عامة")
        device.locate("نظرة عامة")
        device.tap("الحساب")
        device.locate("أمان الحساب", clickable=True)
        device.tap("إغلاق", scroll=True)
        device.tap("المنتجات والمخزون")
        device.locate("عروض المتجر والمخزون", scroll=True)
        device.price()
        device.search("البحث في الكتالوج", "لا توجد نتائج مطابقة للبحث.", "مسح البحث")
        device.price()
    else:
        device.tap("المهمة")
        device.locate("المهمة الحالية", scroll=True)
        if not find(device.nodes(), "سجل المهام", device.package, clickable=True):
            device.tap("المزيد")
        device.tap("سجل المهام")
        device.locate("راجع مهام التوصيل التي أكملتها.")
        device.tap("العودة إلى المهمة", scroll=True)
        device.locate("مركز المهمة")


def verify_customer_services(device, history_ids=None):
    """Read the independent service histories without creating requests."""
    device.package = PACKAGES["customer"]
    device.tap("الرئيسية")
    for index, (entry, heading, history, field, item) in enumerate((
        ("توصيل الطرود", "خدمة الطرود", "طلبات الطرود السابقة", "البحث برقم الطرد في السجل", "طرد"),
        ("نقل الركاب", "نقل الركاب", "سجل الرحلات", "البحث برقم الرحلة في السجل", "رحلة"),
    )):
        device.tap(entry, scroll=True)
        try:
            device.locate(heading, scroll=True)
            device.locate(history, scroll=True)
            if history_ids:
                record_id = history_ids[index]
                device.tap(field, scroll=True)
                device.adb("shell", "input", "text", str(record_id))
                device.adb("shell", "input", "keyevent", "4")
                try:
                    device.locate(f"{item} #{record_id}", scroll=True)
                finally:
                    device.tap("مسح البحث", scroll=True)
        finally:
            device.tap("الرئيسية")


def verify_directions_confirmation(device, destination):
    """Inspect the current synthetic mission without opening an external app."""
    device.package = PACKAGES["captain"]
    label = {"pickup": "الاتجاهات إلى نقطة الاستلام",
             "delivery": "الاتجاهات إلى نقطة التسليم"}[destination]
    device.tap(label, scroll=True)
    try:
        device.locate("مشاركة العنوان وفتح الخرائط")
    finally:
        device.tap("إلغاء", scroll=True)
    device.locate(label, clickable=True, scroll=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial", required=True, help="Authorized Android device serial")
    parser.add_argument("--role", choices=PACKAGES, required=True,
                        help="Foreground development client, opened with ./dev live up ROLE")
    parser.add_argument("--directions", choices=("pickup", "delivery"),
                        help="Check and cancel directions on an existing synthetic Captain mission")
    parser.add_argument("--customer-services", action="store_true",
                        help="Inspect parcel and ride histories without creating requests")
    parser.add_argument("--customer-service-ids", nargs=2, type=int, metavar=("PARCEL_ID", "RIDE_ID"),
                        help="Verify search readback of two existing synthetic history records")
    args = parser.parse_args()
    if args.customer_service_ids and (not args.customer_services or min(args.customer_service_ids) < 1):
        parser.error("--customer-service-ids requires --customer-services and positive IDs")
    if args.customer_services and (args.role != "customer" or args.directions):
        parser.error("--customer-services requires --role customer without --directions")
    if args.directions and args.role != "captain":
        parser.error("--directions requires --role captain")
    try:
        device = Device(args.serial)
        if args.customer_services:
            verify_customer_services(device, args.customer_service_ids)
        elif args.directions:
            verify_directions_confirmation(device, args.directions)
        else:
            journey(device, args.role)
    except (OSError, RuntimeError, subprocess.SubprocessError, ET.ParseError) as error:
        print(f"BLOCKED {args.role}: {error}")
        return 1
    result = ("service history readback" if args.customer_services else
              "directions confirmation and cancellation" if args.directions else "read-only journey")
    print(f"PASS {args.role}: Android {result}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
