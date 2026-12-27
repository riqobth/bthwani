"""Connect installed Android development clients to the local preview."""
import ipaddress
import json
import re
import shlex
from pathlib import Path
import shutil
import subprocess
import sys
import time
from urllib.parse import quote

def valid_serial(value):
    if re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._:-]{0,255}", value):
        return True
    ipv6 = re.fullmatch(r"\[([0-9a-fA-F:]+)\]:([0-9]{1,5})", value)
    if ipv6:
        try:
            ipaddress.IPv6Address(ipv6[1])
            return 1 <= int(ipv6[2]) <= 65535
        except ValueError:
            return False
    return False


def authorized_devices(adb, options, report=False):
    result = subprocess.run([adb, "devices"], **options)
    if result.returncode:
        raise RuntimeError("ADB device discovery failed")
    devices = result.stdout.splitlines()[1:]
    connected = []
    for line in devices:
        fields = line.split()
        if len(fields) >= 2 and fields[1] == "device" and valid_serial(fields[0]):
            connected.append(fields[0])
        elif report and len(fields) >= 2 and valid_serial(fields[0]):
            print(f"Android {fields[0]}: {fields[1]}; unlock and authorize USB debugging.", flush=True)
    # A phone may appear over USB, TCP and mDNS. Prefer USB.
    devices_by_id = {}
    for serial in sorted(connected, key=lambda s: (":" in s or s.startswith("adb-"), s)):
        try:
            identity = subprocess.run([adb, "-s", serial, "shell", "getprop", "ro.serialno"], **options)
            device_id = identity.stdout.strip() if identity.returncode == 0 else ""
        except (OSError, subprocess.TimeoutExpired):
            device_id = ""
        devices_by_id.setdefault(device_id if device_id.lower() not in ("", "unknown", "null") else serial, serial)
    return list(devices_by_id.values())


def forward_ports(adb, serial, ports, options):
    result = subprocess.run([adb, "-s", serial, "reverse", "--list"], **options)
    if result.returncode:
        raise RuntimeError("cannot inspect reverse mappings")
    mappings = {parts[-2]: parts[-1] for line in result.stdout.splitlines() if len(parts := line.split()) >= 2}
    changed = False
    for port in dict.fromkeys(ports):
        address = f"tcp:{port}"
        if mappings.get(address) == address:
            continue
        if address in mappings:
            raise RuntimeError(f"{address} already forwards elsewhere")
        result = subprocess.run([adb, "-s", serial, "reverse", "--no-rebind", address, address], **options)
        if result.returncode:
            raise RuntimeError(f"cannot forward {address}")
        changed = True
    return changed


def watch(ports):
    if not ports or any(type(port) is not int or not 1 <= port <= 65535 for port in ports):
        raise SystemExit("Invalid TCP ports.")
    adb = shutil.which("adb") or str(Path.home() / ".local/bin/adb")
    options = dict(capture_output=True, text=True, timeout=15)
    previous_errors = set()
    while True:
        errors = set()
        try:
            for serial in authorized_devices(adb, options):
                try:
                    if forward_ports(adb, serial, ports, options):
                        print(f"Android {serial}: restored development port forwarding.", flush=True)
                except (OSError, subprocess.TimeoutExpired, RuntimeError) as error:
                    errors.add(f"{serial}: {error}")
        except (OSError, subprocess.TimeoutExpired, RuntimeError) as error:
            errors.add(type(error).__name__)
        for error in errors - previous_errors:
            print(f"Android bridge: {error}", flush=True)
        previous_errors = errors
        time.sleep(5)


def connect(root, roles, apps, api_ports):
    adb = shutil.which("adb") or str(Path.home() / ".local/bin/adb")
    options = dict(capture_output=True, text=True, timeout=15)
    # ADB shell joins arguments on the device; only known roles and validated
    # identifiers may cross that command boundary.
    mobile = [role for role in roles if role != "operator"]
    if any(role not in ("customer", "merchant", "captain") for role in mobile):
        print("Android: unsupported mobile role; Web previews remain available.", flush=True)
        return
    try:
        ports = [apps[role]["ui_port"] for role in mobile] + list(api_ports)
        if any(type(port) is not int or not 1 <= port <= 65535 for port in ports):
            raise ValueError("invalid TCP port")
        configurations = []
        for role in mobile:
            config = json.loads((root / "apps" / role / "app.json").read_text())["expo"]
            package = config["android"]["package"]
            scheme = config["scheme"]
            if not isinstance(package, str) or not re.fullmatch(r"[A-Za-z][A-Za-z0-9_]*(?:\.[A-Za-z][A-Za-z0-9_]*)+", package):
                raise ValueError("invalid Android package")
            if not isinstance(scheme, str) or not re.fullmatch(r"[A-Za-z][A-Za-z0-9+.-]*", scheme):
                raise ValueError("invalid development scheme")
            configurations.append((role, scheme, package))
        connected = authorized_devices(adb, options, report=True)
    except (OSError, subprocess.TimeoutExpired, RuntimeError, ValueError, KeyError, TypeError):
        print("Android: ADB or preview configuration unavailable; Web previews remain available.", flush=True)
        return
    if not connected:
        print("Android: no authorized device; reconnect and run up again.", flush=True)
        return
    for serial in connected:
        try:
            forward_ports(adb, serial, ports, options)
            installed_roles = []
            for role, scheme, package in configurations:
                installed = subprocess.run([adb, "-s", serial, "shell", "pm", "path", package], **options)
                if installed.returncode or not installed.stdout.startswith("package:"):
                    print(f"Android {serial}: {role} development client not installed.", flush=True)
                    continue
                installed_roles.append((role, scheme, package))
            if not installed_roles:
                continue
            # Android has one foreground activity. Request each client and
            # leave Customer in front when it is among the selected roles.
            ordered = sorted(reversed(installed_roles), key=lambda item: item[0] == "customer")
            for role, scheme, package in ordered:
                url = quote(f"http://127.0.0.1:{apps[role]['ui_port']}", safe="")
                link = f"{scheme}://expo-development-client/?url={url}"
                try:
                    result = subprocess.run([adb, "-s", serial, "shell", "am", "start", "-W", "-a",
                                             "android.intent.action.VIEW", "-d", shlex.quote(link), "-p", package], **options)
                    if result.returncode or "Error" in result.stdout or "Error" in result.stderr:
                        print(f"Android {serial}: could not open {role}.", flush=True)
                    else:
                        print(f"Android {serial}: launch requested for {role}.", flush=True)
                except (OSError, subprocess.TimeoutExpired):
                    print(f"Android {serial}: could not open {role}; retry its launch.", flush=True)
        except (OSError, subprocess.TimeoutExpired, RuntimeError, ValueError, KeyError) as error:
            print(f"Android {serial}: connection failed ({type(error).__name__}); retry up.", flush=True)


if __name__ == "__main__":
    if len(sys.argv) < 3 or sys.argv[1] != "--watch":
        raise SystemExit("usage: android.py --watch PORT ...")
    watch([int(port) for port in sys.argv[2:]])
