#!/usr/bin/env python3
"""Verify generated Go and TypeScript OpenAPI bindings match openapi.json."""
import os
import json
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


PUBLIC_STOCK_FIELDS = {
    "stockQty", "centralStockQty", "pickupStock", "availableBase",
    "centralAvailableBase", "maxBundles", "stockAttention", "stockId",
}


def public_stock_fields(schema, schemas, path=(), visited=frozenset()):
    """Find Store-only stock fields in a public response, including referenced schemas."""
    if not isinstance(schema, dict):
        return
    reference = schema.get("$ref", "")
    if reference.startswith("#/components/schemas/"):
        name = reference.rsplit("/", 1)[-1]
        if name not in visited and name in schemas:
            yield from public_stock_fields(schemas[name], schemas, path, visited | {name})
    for name, child in schema.get("properties", {}).items():
        if name in PUBLIC_STOCK_FIELDS:
            yield ".".join((*path, name))
        yield from public_stock_fields(child, schemas, (*path, name), visited)
    if "items" in schema:
        yield from public_stock_fields(schema["items"], schemas, (*path, "[]"), visited)
    for composition in ("oneOf", "anyOf", "allOf"):
        for child in schema.get(composition, []):
            yield from public_stock_fields(child, schemas, path, visited)


def check_public_stock_contracts():
    spec = json.loads(SPEC.read_text())
    schemas = spec["components"]["schemas"]
    violations = []
    for path, operations in spec["paths"].items():
        if not path.startswith("/public/"):
            continue
        for method, operation in operations.items():
            if not isinstance(operation, dict):
                continue
            for status, response in operation.get("responses", {}).items():
                if not status.startswith("2"):
                    continue
                for media in response.get("content", {}).values():
                    for field in public_stock_fields(media.get("schema", {}), schemas):
                        violations.append(f"{method.upper()} {path} {field}")
    if violations:
        raise SystemExit("Store stock fields in public responses: " + ", ".join(violations))


def main():
    check_public_stock_contracts()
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
