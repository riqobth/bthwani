"""Optional native-target export qualification; not an APK/IPA or device test."""
import hashlib
import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[4]
APPS = ("customer", "merchant", "captain")
PLATFORMS = ("android", "ios")


def verify_bundle(root, platform):
    metadata = json.loads((root / "metadata.json").read_text())
    if metadata["bundler"] != "metro":
        raise ValueError("Expected Metro export")
    relative = Path(metadata["fileMetadata"][platform]["bundle"])
    bundle = (root / relative).resolve()
    if relative.is_absolute() or not bundle.is_relative_to(root.resolve()):
        raise ValueError("Bundle must be within export directory")
    if bundle.suffix != ".hbc" or not bundle.is_file() or not bundle.stat().st_size:
        raise ValueError("Expected nonempty native Hermes bundle")
    with bundle.open("rb") as stream:
        return bundle.stat().st_size, hashlib.file_digest(stream, "sha256").hexdigest()


def parse_args(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--platform", choices=PLATFORMS, action="append",
                        help="Export only this target (default: both)")
    return parser.parse_args(argv)


def main():
    platforms = tuple(dict.fromkeys(parse_args().platform or PLATFORMS))
    env = {key: value for key, value in os.environ.items()
           if not key.startswith("EXPO_PUBLIC_")}
    env.update(CI="1", EXPO_OFFLINE="1", EXPO_NO_TELEMETRY="1",
               EXPO_NO_DOTENV="1",
               EXPO_PUBLIC_API_URL="http://127.0.0.1:60282",
               EXPO_PUBLIC_IDENTITY_URL="http://127.0.0.1:60281")
    with tempfile.TemporaryDirectory(prefix="bthwani-native-bundles-") as tmp:
        for app in APPS:
            for platform in platforms:
                dest = Path(tmp) / f"{app}-{platform}"
                subprocess.run(["node_modules/.bin/expo", "export", "--platform",
                                platform, "--output-dir", str(dest), "--max-workers", "2"],
                               cwd=ROOT / "apps" / app, env=env, check=True)
                size, digest = verify_bundle(dest, platform)
                print(f"PASS native bundle {app} {platform}: {size} bytes SHA256 {digest}",
                      flush=True)
    print("PASS requested native target exports; not device or distribution acceptance", flush=True)


if __name__ == "__main__":
    main()
