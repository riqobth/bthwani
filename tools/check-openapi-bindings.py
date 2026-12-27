#!/usr/bin/env python3
"""Verify generated Go and TypeScript OpenAPI bindings match openapi.json."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
TOOLCHAIN = Path.home() / ".local/share/bthwani/toolchain"
SPEC = ROOT / "backend/contracts/http/openapi.json"
GO_OUT = ROOT / "backend/internal/transport/httpapi/api.gen.go"
TS_OUT = ROOT / "packages/api-client/src/generated/api.generated.ts"


def resolve(env_names, fallback, cmd_name):
    for name in env_names:
        val = os.environ.get(name)
        if val and Path(val).is_file():
            return str(Path(val).resolve())
    if fallback.is_file():
        return str(fallback.resolve())
    found = shutil.which(cmd_name)
    if found:
        return found
    raise SystemExit(f"Missing {cmd_name}; set {env_names[0]} or add it to PATH.")


def main():
    oapi = resolve(("OAPI", "BTHWANI_OAPI"), TOOLCHAIN / "oapi-codegen-2.9.0/oapi-codegen", "oapi-codegen")
    ts_openapi = resolve(
        ("TS_OPENAPI", "BTHWANI_TS_OPENAPI"),
        ROOT / "packages/api-client/node_modules/.bin/openapi-typescript",
        "openapi-typescript",
    )

    with tempfile.TemporaryDirectory(prefix="bthwani-openapi-") as tmp:
        tmp_go = Path(tmp) / "api.gen.go"
        tmp_ts = Path(tmp) / "api.generated.ts"
        subprocess.run(
            [oapi, "-generate", "types,std-http-server,spec", "-package", "httpapi", "-o", str(tmp_go), str(SPEC)],
            check=True,
            cwd=ROOT / "backend",
            stdout=subprocess.DEVNULL,
        )
        subprocess.run(
            [ts_openapi, str(SPEC), "-o", str(tmp_ts)],
            check=True,
            stdout=subprocess.DEVNULL,
        )

        stale = []
        if tmp_go.read_bytes() != GO_OUT.read_bytes():
            stale.append(str(GO_OUT.relative_to(ROOT)))
        if tmp_ts.read_bytes() != TS_OUT.read_bytes():
            stale.append(str(TS_OUT.relative_to(ROOT)))
        if stale:
            raise SystemExit("Stale OpenAPI bindings: " + ", ".join(stale))

    print("PASS OpenAPI Go and TypeScript bindings match backend/contracts/http/openapi.json")


if __name__ == "__main__":
    main()
