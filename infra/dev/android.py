"""Connect installed Android development clients to the local preview."""
import ipaddress
import json
import re
import shlex
from pathlib import Path
import shutil
import subprocess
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
        devices = subprocess.run([adb, "devices"], **options).stdout.splitlines()[1:]
    except (OSError, subprocess.TimeoutExpired, ValueError, KeyError, TypeError):
        print("Android: ADB or preview configuration unavailable; Web previews remain available.", flush=True)
        return
    connected = []
    for line in devices:
        fields = line.split()
        if len(fields) >= 2 and fields[1] == "device":
            if valid_serial(fields[0]):
                connected.append(fields[0])
        elif len(fields) >= 2:
            print(f"Android {fields[0]}: {fields[1]}; unlock and authorize USB debugging.", flush=True)
    if not connected:
        print("Android: no authorized device; reconnect and run up again.", flush=True)
        return
    # USB, TCP and mDNS can all refer to the same physical phone.
    # Prefer USB when available, and send each launch only once per phone.
    devices_by_id = {}
    for serial in sorted(connected, key=lambda s: (":" in s or s.startswith("adb-"), s)):
        try:
            identity = subprocess.run([adb, "-s", serial, "shell", "getprop", "ro.serialno"], **options)
            device_id = identity.stdout.strip() if identity.returncode == 0 else ""
        except (OSError, subprocess.TimeoutExpired):
            device_id = ""
        devices_by_id.setdefault(device_id if device_id.lower() not in ("", "unknown", "null") else serial, serial)
    for serial in devices_by_id.values():
        try:
            if any(subprocess.run([adb, "-s", serial, "reverse", f"tcp:{port}", f"tcp:{port}"], **options).returncode for port in dict.fromkeys(ports)):
                print(f"Android {serial}: port forwarding failed; reconnect and retry.", flush=True)
                continue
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
        except (OSError, subprocess.TimeoutExpired, ValueError, KeyError) as error:
            print(f"Android {serial}: connection failed ({type(error).__name__}); retry up.", flush=True)
