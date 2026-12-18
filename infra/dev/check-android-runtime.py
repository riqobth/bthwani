"""Report observed native module failures in running Android development clients.

Reads device logs locally without clearing them or printing their contents.
An absence of observed errors does not establish full runtime compatibility.
"""
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
ROLES = ("customer", "merchant", "captain")


def missing_modules(log):
    return sorted(set(re.findall(r"Cannot find native module ['\"]([A-Za-z0-9_.]+)['\"]", log)))


def main():
    adb = shutil.which("adb") or str(Path.home() / ".local/bin/adb")

    def run(*args):
        return subprocess.run([adb, *args], capture_output=True, text=True, timeout=15)

    try:
        devices = run("devices")
        if devices.returncode:
            print("ADB device discovery failed.")
            return 1
        serials = [line.split()[0] for line in devices.stdout.splitlines()[1:]
                   if len(line.split()) >= 2 and line.split()[1] == "device"]
        if not serials:
            print("No authorized Android device connected.")
            return 1
        failed = False
        for serial in serials:
            for role in ROLES:
                config = json.loads((ROOT / "apps" / role / "app.json").read_text())
                package = config["expo"]["android"]["package"]
                prefix = ("-s", serial)
                installed = run(*prefix, "shell", "pm", "path", package)
                if installed.returncode or not installed.stdout.startswith("package:"):
                    print(f"{role}: development client not installed.")
                    failed = True
                    continue
                process = run(*prefix, "shell", "pidof", package)
                pids = process.stdout.split()
                if not pids or not all(pid.isdigit() for pid in pids):
                    print(f"{role}: process not running; runtime status unknown.")
                    failed = True
                    continue
                for pid in pids:
                    logs = run(*prefix, "logcat", "-d", f"--pid={pid}", "-t", "1000",
                               "-s", "ReactNativeJS:E", "AndroidRuntime:E")
                    if logs.returncode:
                        print(f"{role}: could not read process logs.")
                        failed = True
                        continue
                    missing = missing_modules(logs.stdout)
                    if missing:
                        print(f"{role}: observed missing native modules: {', '.join(missing)}")
                        failed = True
                    else:
                        print(f"{role}: no missing native module errors observed in recent process logs.")
        print("This diagnostic does not verify complete application functionality.")
        return int(failed)
    except (OSError, subprocess.TimeoutExpired, ValueError, KeyError) as error:
        print(f"Android diagnostic unavailable ({type(error).__name__}).")
        return 1


if __name__ == "__main__":
    sys.exit(main())
