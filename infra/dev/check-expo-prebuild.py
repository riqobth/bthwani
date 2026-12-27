#!/usr/bin/env python3
"""Generate native source in temporary EAS archive copies. Never compile or submit."""
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[2]
ROLES = ("customer", "merchant", "captain")
ANDROID = "{http://schemas.android.com/apk/res/android}"


def run(command: list[str], cwd: Path, env: dict[str, str]) -> None:
    result = subprocess.run(command, cwd=cwd, env=env, stdin=subprocess.DEVNULL,
                            capture_output=True, text=True, check=False)
    # CLI output can contain native configuration values. Keep it out of logs.
    if result.returncode:
        raise RuntimeError(f"{command[0]} {command[1]} failed with exit {result.returncode}")


def verify_native(app: Path, role: str) -> None:
    manifest = ET.parse(app / "android/app/src/main/AndroidManifest.xml")
    application = manifest.find("application")
    if application is None or application.get(ANDROID + "supportsRtl") != "true":
        raise RuntimeError(f"{role}: Android RTL support missing")
    permissions = {p.get(ANDROID + "name") for p in manifest.findall("uses-permission")}
    if ("android.permission.ACCESS_BACKGROUND_LOCATION" in permissions) != (role == "captain"):
        raise RuntimeError(f"{role}: Android background location mismatch")
    metadata = {p.get(ANDROID + "name") for p in manifest.findall(".//meta-data")}
    if "com.google.android.geo.API_KEY" not in metadata:
        raise RuntimeError(f"{role}: missing Android Maps configuration")
    application_metadata = {p.get(ANDROID + "name"): p.get(ANDROID + "value")
                            for p in application.findall("meta-data")}
    port = {"customer": 61100, "merchant": 61101, "captain": 61102}[role]
    if (application_metadata.get("DEV_CLIENT_DEFAULT_LAUNCHER_URL") != f"http://127.0.0.1:{port}"
            or application_metadata.get("DEV_CLIENT_TRY_TO_LAUNCH_LAST_BUNDLE") == "false"):
        raise RuntimeError(f"{role}: Android development launcher configuration mismatch")
    if not (app / "android/app/google-services.json").is_file():
        raise RuntimeError(f"{role}: missing Android Firebase configuration")
    resources = app / "android/app/src/main/res"
    if not list(resources.glob("mipmap-*/ic_launcher.webp")) or not list(resources.glob("drawable-*/splashscreen_logo.png")):
        raise RuntimeError(f"{role}: missing generated Android launch assets")
    plist = next((app / "ios").glob("*/Info.plist"))
    if not list((app / "ios").glob("*/Images.xcassets/AppIcon.appiconset/Contents.json")) or not list(
        (app / "ios").glob("*/Images.xcassets/SplashScreenLogo.imageset/Contents.json")
    ):
        raise RuntimeError(f"{role}: missing generated iOS launch assets")
    info = plistlib.loads(plist.read_bytes())
    if not info.get("ExpoLocalization_forcesRTL") or info.get("CFBundleLocalizations") != ["ar"]:
        raise RuntimeError(f"{role}: iOS Arabic RTL configuration missing")
    if ("location" in info.get("UIBackgroundModes", [])) != (role == "captain"):
        raise RuntimeError(f"{role}: iOS background location mismatch")
    if not info.get("NSMicrophoneUsageDescription"):
        raise RuntimeError(f"{role}: missing iOS microphone explanation")
    bundle = f"com.bthwani.{role}.dev"
    project = next((app / "ios").glob("*.xcodeproj/project.pbxproj")).read_text()
    gradle = (app / "android/app/build.gradle").read_text()
    if bundle not in project or bundle not in gradle:
        raise RuntimeError(f"{role}: native application identifier mismatch")


def main() -> None:
    if not shutil.which("eas") or not shutil.which("pnpm"):
        raise SystemExit("Authenticated EAS CLI and pnpm are required.")
    base = {**os.environ, "CI": "1", "EXPO_NO_TELEMETRY": "1", "EXPO_OFFLINE": "1"}
    with tempfile.TemporaryDirectory(prefix="bthwani-native-source-") as temp:
        for role in ROLES:
            local = ROOT / "apps" / role
            services = local / "google-services.json"
            settings = local / ".native-dev.json"
            if not services.is_file() or not settings.is_file():
                raise SystemExit(f"{role}: local native configuration is required.")
            maps_key = json.loads(settings.read_text()).get("googleMapsAndroidApiKey")
            if not maps_key:
                raise SystemExit(f"{role}: local Maps key is required.")
            archive = Path(temp) / role
            run(["eas", "build:inspect", "--platform", "android", "--profile", "development",
                 "--stage", "archive", "--output", str(archive)], local, base)
            workspaces = [p.relative_to(ROOT) for group in ("apps", "packages")
                          for p in (ROOT / group).iterdir() if p.is_dir()]
            for relative in [Path("."), *workspaces]:
                source = ROOT / relative / "node_modules"
                target = archive / relative / "node_modules"
                if source.is_dir() and target.parent.is_dir() and not target.exists():
                    target.symlink_to(source, target_is_directory=True)
            env = {**base, "GOOGLE_SERVICES_JSON": str(services),
                   "GOOGLE_MAPS_ANDROID_API_KEY": maps_key}
            # Invoke the installed CLI directly. pnpm may repair dependencies
            # before exec, which would rewrite the shared temporary links.
            expo = local / "node_modules/.bin/expo"
            run([str(expo), "prebuild", "--no-install", "--platform", "all"],
                archive / "apps" / role, env)
            verify_native(archive / "apps" / role, role)
            print(f"PASS {role} Android and iOS native source generation")


if __name__ == "__main__":
    main()
