#!/usr/bin/env python3
"""Install the qualified Ubuntu 24.04 amd64 conversation video tools locally."""
import argparse
import hashlib
from pathlib import Path
import platform
import shutil
import subprocess
import tempfile

PACKAGE = "ffmpeg=7:6.1.1-3ubuntu5"
PACKAGE_SHA256 = "1a23baace5f2688a47e28119aedae6993cd638e6279a7227dfc52d9a337a1c17"
BINARY_SHA256 = {
    "ffmpeg": "ed16af623947494a72e284b6eb8ff225f2da22b38b5d5069c2fd4b4ba3384e41",
    "ffprobe": "272f6ebc634a63d9c8b4ca68e964119d980f25154e5aa2c35e5487da48e9a58f",
}
DESTINATION = Path.home() / ".local/share/bthwani/toolchain/ffmpeg-6.1.1/bin"


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def verify(directory):
    for name, expected in BINARY_SHA256.items():
        binary = directory / name
        if not binary.is_file() or digest(binary) != expected:
            return False
        subprocess.run([str(binary), "-version"], check=True, stdout=subprocess.DEVNULL)
    return True


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--deb", type=Path, help="Use an already downloaded, checksum-verified package")
    args = parser.parse_args()
    release = platform.freedesktop_os_release()
    if platform.machine() != "x86_64" or release.get("ID") != "ubuntu" or release.get("VERSION_ID") != "24.04":
        raise SystemExit("The qualified local package requires Ubuntu 24.04 amd64.")
    if verify(DESTINATION):
        print(DESTINATION / "ffmpeg")
        return
    DESTINATION.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="bthwani-video-tool-") as temporary:
        work = Path(temporary)
        if args.deb:
            package = args.deb.resolve()
        else:
            subprocess.run(["apt-get", "download", PACKAGE], cwd=work, check=True,
                           stdout=subprocess.DEVNULL)
            packages = list(work.glob("*.deb"))
            if len(packages) != 1:
                raise SystemExit("Expected one Ubuntu package.")
            package = packages[0]
        if digest(package) != PACKAGE_SHA256:
            raise SystemExit("The Ubuntu package checksum does not match.")
        subprocess.run(["dpkg-deb", "-x", str(package), str(work / "root")], check=True)
        source = work / "root/usr/bin"
        if not verify(source):
            raise SystemExit("The extracted binaries do not match.")
        DESTINATION.mkdir(parents=True, exist_ok=True)
        for name in BINARY_SHA256:
            shutil.copy2(source / name, DESTINATION / name)
    print(DESTINATION / "ffmpeg")


if __name__ == "__main__":
    main()
