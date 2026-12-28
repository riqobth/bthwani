#!/usr/bin/env python3
"""Inspect local EAS archive staging. Does not start a build or upload an archive."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
APPS = ("customer", "merchant", "captain")
LOCAL_NAMES = {".git", ".nx", ".scannerwork", ".postman", ".impeccable",
               "node_modules", "google-services.json", "GoogleService-Info.plist",
               ".native-dev.json", "credentials.json"}
PRIVATE_SUFFIXES = (".pem", ".key", ".p12", ".jks", ".keystore")


def inspect_files(archive: Path, app: str) -> None:
    required = (
        f"apps/{app}/app.json", f"apps/{app}/app.config.js",
        f"apps/{app}/package.json", f"apps/{app}/eas.json",
        "package.json", "pnpm-lock.yaml", "pnpm-workspace.yaml",
        "infra/dev/expo-native-config.cjs", "packages/api-client/src/index.ts",
        "packages/ui/src/expo/features/order-conversation/OrderConversation.tsx",
        "packages/design-system/src/brand/assets/native-icon.png", "packages/design-system/src/brand/assets/adaptive-foreground.png",
        "packages/design-system/src/brand/assets/splash-mark.png",
    )
    for name in required:
        if not (archive / name).is_file():
            raise RuntimeError(f"{app}: missing {name}")
    for directory, dirs, files in os.walk(archive, followlinks=False):
        for name in dirs + files:
            if (name in LOCAL_NAMES or name.endswith(PRIVATE_SUFFIXES)
                or (name.startswith(".env") and name != ".env.example")):
                raise RuntimeError(f"{app}: unexpected local file {Path(directory, name).relative_to(archive)}")


def main() -> None:
    eas = shutil.which("eas")
    if not eas:
        raise SystemExit("Install the qualified EAS CLI before inspecting archives.")
    env = {**os.environ, "CI": "1", "EXPO_NO_TELEMETRY": "1"}
    with tempfile.TemporaryDirectory(prefix="bthwani-eas-archive-") as temp:
        for app in APPS:
            for profile, platform in (("development", "android"), ("qualification", "android"),
                                      ("qualification", "ios")):
                archive = Path(temp) / app / profile / platform
                result = subprocess.run(
                    [eas, "build:inspect", "--platform", platform, "--profile", profile,
                     "--stage", "archive", "--output", str(archive)],
                    cwd=ROOT / "apps" / app, env=env, capture_output=True, text=True,
                    stdin=subprocess.DEVNULL, check=False,
                )
                if result.returncode:
                    raise SystemExit(f"{app} {profile} {platform}: EAS archive inspection failed "
                                     f"(exit {result.returncode}); check CLI login and configuration.")
                inspect_files(archive, app)
                print(f"PASS {app} {profile} {platform} archive contents")


if __name__ == "__main__":
    main()
