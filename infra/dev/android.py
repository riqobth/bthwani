"""Connect installed Android development clients to the local preview."""
import json
from pathlib import Path
import shutil
import subprocess
from urllib.parse import quote


def connect(root, roles, apps, api_ports):
    adb = shutil.which("adb") or str(Path.home() / ".local/bin/adb")
    def run(*args):
        return subprocess.run([adb, *args], capture_output=True, text=True, timeout=15)

    try:
        devices = run("devices").stdout.splitlines()[1:]
    except (OSError, subprocess.TimeoutExpired):
        print("Android: ADB unavailable; Web previews remain available.", flush=True)
        return
    connected = []
    for line in devices:
        fields = line.split()
        if len(fields) >= 2 and fields[1] == "device":
            connected.append(fields[0])
        elif len(fields) >= 2:
            print(f"Android {fields[0]}: {fields[1]}; unlock and authorize USB debugging.", flush=True)
    if not connected:
        print("Android: no authorized device; reconnect and run up again.", flush=True)
        return
    mobile = [role for role in roles if role != "operator"]
    # USB, TCP and mDNS can all refer to the same physical phone.
    # Prefer USB when available, and send each launch only once per phone.
    devices_by_id = {}
    for serial in sorted(connected, key=lambda s: (":" in s or s.startswith("adb-"), s)):
        try:
            identity = run("-s", serial, "shell", "getprop", "ro.serialno")
            device_id = identity.stdout.strip() if identity.returncode == 0 else ""
        except (OSError, subprocess.TimeoutExpired):
            device_id = ""
        devices_by_id.setdefault(device_id if device_id.lower() not in ("", "unknown", "null") else serial, serial)
    for serial in devices_by_id.values():
        try:
            ports = [apps[role]["ui_port"] for role in mobile] + list(api_ports)
            if any(run("-s", serial, "reverse", f"tcp:{port}", f"tcp:{port}").returncode for port in ports):
                print(f"Android {serial}: port forwarding failed; reconnect and retry.", flush=True)
                continue
            installed_roles = []
            for role in mobile:
                config = json.loads((root / "apps" / role / "app.json").read_text())["expo"]
                package = config["android"]["package"]
                installed = run("-s", serial, "shell", "pm", "path", package)
                if installed.returncode or not installed.stdout.startswith("package:"):
                    print(f"Android {serial}: {role} development client not installed.", flush=True)
                    continue
                installed_roles.append((role, config, package))
            if not installed_roles:
                continue
            # Android has one foreground activity. Opening several development
            # clients in succession races their asynchronous startup.
            role, config, package = next(
                (item for item in installed_roles if item[0] == "customer"), installed_roles[-1])
            url = quote(f"http://127.0.0.1:{apps[role]['ui_port']}", safe="")
            link = f"{config['scheme']}://expo-development-client/?url={url}"
            result = run("-s", serial, "shell", "am", "start", "-W", "-a",
                         "android.intent.action.VIEW", "-d", link, "-p", package)
            if result.returncode or "Error" in result.stdout or "Error" in result.stderr:
                print(f"Android {serial}: could not open {role}.", flush=True)
            else:
                print(f"Android {serial}: launch requested for {role}.", flush=True)
        except (OSError, subprocess.TimeoutExpired, ValueError, KeyError) as error:
            print(f"Android {serial}: connection failed ({type(error).__name__}); retry up.", flush=True)
