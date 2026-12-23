"""Resolve same-run CI executables or build the requested local fixture."""
import os
import pathlib
import shutil
import subprocess


def runtime_binary(name, destination, source, *, cwd, linux=False):
    bundle = os.environ.get("BTHWANI_QUALIFICATION_BIN_DIR")
    if bundle:
        binary = pathlib.Path(bundle).resolve() / name
        if not binary.is_file() or not os.access(binary, os.X_OK):
            raise RuntimeError(f"missing or non-executable runtime artifact: {name}")
        return binary
    binary = pathlib.Path(destination) / name
    go = os.environ.get("BTHWANI_GO") or shutil.which("go")
    if not go:
        raise RuntimeError(f"Go compiler unavailable for {name}")
    env = dict(os.environ)
    if linux:
        env.update(CGO_ENABLED="0", GOOS="linux")
    subprocess.run(
        [go, "build", "-mod=readonly", "-o", str(binary), source],
        cwd=cwd, env=env, check=True, timeout=120,
    )
    return binary
