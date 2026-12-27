"""Air pre-build. Validate the active schema and stage generated bindings first."""
import fcntl
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

from sql_sources import query_sources, query_inputs, expected_outputs, verify_outputs
from sqlc_schema import generate_staged_sqlc, stage_sqlc_inputs


def install_fingerprint(root):
    """Hash actual frozen, script-free pnpm installation inputs."""
    files = [root / name for name in ("package.json", "pnpm-lock.yaml", "pnpm-workspace.yaml")]
    for folder in ("apps", "packages"):
        files.extend(sorted((root / folder).glob("*/package.json")))
    npm_config = root / ".npmrc"
    if npm_config.is_file():
        files.append(npm_config)
    digest = hashlib.sha256()
    for file in files:
        if file.name == "package.json":
            manifest = json.loads(file.read_bytes())
            # Live always passes --ignore-scripts and starts binaries directly.
            manifest.pop("scripts", None)
            content = json.dumps(manifest, sort_keys=True).encode()
        else:
            content = file.read_bytes()
        digest.update(str(file.relative_to(root)).encode() + b"\0")
        digest.update(hashlib.sha256(content).digest())
    return digest.digest()


def refresh_schema_manifest(base, manifest):
    """Regenerate the migration inventory from the current local SQL sources."""
    migrations = sorted((base / "database/migrations").glob("*.sql"))
    if not migrations:
        raise SystemExit("No local SQL migrations found.")
    content = "".join(
        f"{hashlib.sha256(path.read_bytes()).hexdigest()}  {path.relative_to(base)}\n"
        for path in migrations
    ).encode()
    if manifest.exists() and manifest.read_bytes() == content:
        return False
    with tempfile.NamedTemporaryFile(dir=manifest.parent, delete=False) as output:
        temporary = Path(output.name)
        output.write(content)
    try:
        temporary.chmod(manifest.stat().st_mode & 0o777 if manifest.exists() else 0o644)
        temporary.replace(manifest)
    finally:
        temporary.unlink(missing_ok=True)
    return True


def check_schema(base=Path("."), manifest=Path("../infra/dev/migrations.sha256")):
    source = manifest.read_bytes()
    entries = [line.split() for line in source.decode().splitlines()]
    expected = [name for _, name in entries]
    actual = sorted(str(p.relative_to(base)) for p in (base / "database/migrations").glob("*.sql"))
    if actual != expected:
        detail = []
        for label, files in (("Unlisted", set(actual) - set(expected)),
                             ("Missing", set(expected) - set(actual))):
            if files:
                names = ", ".join(sorted(files)[:5])
                suffix = f" (+{len(files) - 5} more)" if len(files) > 5 else ""
                detail.append(f"{label}: {names}{suffix}.")
        if not detail:
            detail.append("Manifest order differs or contains duplicate entries.")
        raise SystemExit("Migration set changed. " + " ".join(detail) + " Refresh the local manifest with ./dev live up.")
    for digest, name in entries:
        if hashlib.sha256((base / name).read_bytes()).hexdigest() != digest:
            raise SystemExit(f"Migration checksum changed in {name}; refresh the local manifest with ./dev live up.")
    return source


def check_schema_state(base=Path("."), manifest=Path("../infra/dev/migrations.sha256"), applied=None):
    """Classify schema readiness without performing migrations or modifying history."""
    try:
        schema = check_schema(base, manifest)
    except SystemExit as error:
        return "invalid", "schema validation blocked: " + str(error)
    except (OSError, ValueError, UnicodeError):
        return "invalid", "schema manifest unreadable; inspect local inputs"
    if applied is None:
        return "ok", "schema manifest valid"
    if not applied.exists():
        return "unrecorded", "schema activation not recorded; run ./dev live up"
    try:
        recorded = applied.read_bytes()
    except OSError:
        return "invalid", "schema activation record unreadable; inspect local inputs"
    if recorded == schema:
        return "ok", "schema manifest matches recorded activation"
    if schema.startswith(recorded):
        return "pending", "schema activation pending; run ./dev live up"
    return "corrupted", "applied migration history differs; reset the local profile and run ./dev live up"


def schema_status(base, manifest, applied):
    """Report recorded compatibility without performing migrations or claiming DB health."""
    _, message = check_schema_state(base, manifest, applied)
    return message


def publish_generated(src, dst):
    """Atomically publish changed generated source without broadening access."""
    content = src.read_bytes()
    if dst.exists() and dst.read_bytes() == content:
        return
    temporary = None
    try:
        # The generator and its consumers run as the same development user.
        # NamedTemporaryFile creates an owner-only file in the destination filesystem.
        with tempfile.NamedTemporaryFile(dir=dst.parent, delete=False) as f:
            temporary = Path(f.name)
            f.write(content)
        os.replace(temporary, dst)
    finally:
        if temporary is not None:
            temporary.unlink(missing_ok=True)


def digest_files(files):
    """Hash named file contents, not mtimes or a previous process result."""
    digest = hashlib.sha256()
    for name, path in sorted(files):
        digest.update(name.encode("utf-8") + b"\0")
        digest.update(hashlib.sha256(path.read_bytes()).digest())
    return digest.hexdigest()


def cacheable_sqlc_config(base):
    """Recognize the current self-contained sqlc layout; unknown configs run fresh."""
    base = Path(base)
    prefix = 'version: "2"\nsql:\n'
    separator = "  - engine: postgresql\n"
    text = (base / "sqlc.yaml").read_text()
    if not text.startswith(prefix):
        return False
    blocks = text[len(prefix):].split(separator)
    def query_setting(query):
        files = [query, *(p for p in query_inputs(base) if p.parent == query.parent and p != query)]
        names = [p.relative_to(base).as_posix() for p in files]
        return names[0] if len(names) == 1 else "[" + ", ".join(names) + "]"

    expected = {
        f"    schema: database/migrations\n    queries: {query_setting(query)}\n"
        f"    gen:\n      go:\n        package: queries\n"
        f"        out: {query.parent.relative_to(base).as_posix()}\n"
        "        sql_package: pgx/v5\n        omit_unused_structs: true\n"
        for query in query_sources(base)
    }
    return blocks[0] == "" and len(blocks) == len(expected) + 1 and set(blocks[1:]) == expected


def tool_fingerprint(path):
    """Hash tool binary content via streaming SHA-256 without loading the whole binary into RAM."""
    p = Path(path)
    if p.is_file():
        with p.open("rb") as f:
            return hashlib.file_digest(f, "sha256").digest()
    return str(path).encode("utf-8")


def sqlc_inputs(base, executable):
    base = Path(base)
    paths = [base / "sqlc.yaml", *query_inputs(base),
             *(p for p in (base / "database/migrations").glob("*.sql") if p.is_file())]
    digest = hashlib.sha256(digest_files([
        *((p.relative_to(base).as_posix(), p) for p in paths),
        ("@build.py", Path(__file__)),
        ("@sql_sources.py", Path(__file__).with_name("sql_sources.py")),
        ("@sqlc_schema.py", Path(__file__).with_name("sqlc_schema.py")),
    ]).encode("utf-8"))
    digest.update(b"@sqlc\0" + tool_fingerprint(executable))
    return digest.hexdigest()


def sqlc_evidence(base, inputs):
    """Missing, changed or unexpected output cannot qualify a cache hit."""
    base = Path(base)
    try:
        outputs = verify_outputs(base)
        return inputs + ":" + digest_files([(p.as_posix(), base / p) for p in outputs])
    except (OSError, ValueError):
        return None


def recorded_evidence(path):
    try:
        return path.read_text().strip()
    except (OSError, UnicodeError):
        return None


def openapi_inputs(base, oapi_bin, ts_bin):
    base = Path(base)
    digest = hashlib.sha256()
    paths = [
        ("contracts/http/openapi.json", base / "contracts/http/openapi.json"),
        *((p.relative_to(base).as_posix(), p) for p in sorted((base / "cmd/validate-contract").glob("*.go")) if p.is_file()),
        ("@build.py", Path(__file__)),
    ]
    digest.update(digest_files(paths).encode("utf-8"))
    for label, tool in (("@oapi", oapi_bin), ("@ts_openapi", ts_bin)):
        digest.update(label.encode("utf-8") + b"\0" + tool_fingerprint(tool))
    return digest.hexdigest()


def openapi_evidence(base, inputs):
    base = Path(base)
    targets = [
        ("internal/transport/httpapi/api.gen.go", base / "internal/transport/httpapi/api.gen.go"),
        ("../packages/api-client/src/generated/api.generated.ts", base / "../packages/api-client/src/generated/api.generated.ts"),
    ]
    try:
        return inputs + ":" + digest_files(targets)
    except (OSError, ValueError):
        return None


def validator_command(base, state, spec):
    """Build cmd/validate-contract once per source change instead of running go run every edit."""
    base = Path(base)
    sources = sorted([
        *(p for p in (base / "cmd/validate-contract").glob("*.go") if p.is_file() and not p.name.endswith("_test.go")),
        base / "go.mod",
        base / "go.sum",
    ])
    digest = digest_files([(p.relative_to(base).as_posix(), p) for p in sources if p.is_file()])
    binary = Path(state) / "validate-contract"
    stamp = Path(state) / "validate-contract.hash"
    if not binary.is_file() or recorded_evidence(stamp) != digest:
        subprocess.run(["go", "build", "-mod=readonly", "-o", binary, "./cmd/validate-contract"], check=True)
        stamp.write_text(digest + "\n")
    return [str(binary), spec]


def ensure_sqlc_generated(state, stage, sqlc, queries):
    """Stage sqlc outputs only when SQL inputs, config, or tool binary changed."""
    inputs = sqlc_inputs(Path("."), sqlc)
    record = state / "sqlc-evidence"
    cacheable = cacheable_sqlc_config(Path("."))
    previous = sqlc_evidence(Path("."), inputs)
    reused = cacheable and previous is not None and previous == recorded_evidence(record)
    if not reused:
        stage_sqlc_inputs(Path("."), stage, queries)
        if sqlc_inputs(stage, sqlc) != inputs:
            raise SystemExit("SQL generation inputs changed while staging; retry after the edit")
        generate_staged_sqlc(stage, sqlc)
    return {"inputs": inputs, "record": record, "cacheable": cacheable, "previous": previous, "reused": reused}


def ensure_openapi_generated(state, stage, oapi_bin, ts_bin, spec, server, client):
    """Stage OpenAPI Go and TS outputs only when spec, validator, or tools changed."""
    oapi_in = openapi_inputs(Path("."), oapi_bin, ts_bin)
    oapi_record = state / "openapi-evidence"
    oapi_prev = openapi_evidence(Path("."), oapi_in)
    reused = oapi_prev is not None and oapi_prev == recorded_evidence(oapi_record)
    outputs = {}
    if not reused:
        subprocess.run(validator_command(Path("."), state, spec), check=True)
        subprocess.run([oapi_bin, "-generate", "types,std-http-server,spec",
                        "-package", "httpapi", "-o", stage / server.name, spec], check=True)
        subprocess.run([ts_bin, spec, "-o", stage / client.name], check=True)
        outputs[stage / server.name] = server
        outputs[stage / client.name] = client
    return {"inputs": oapi_in, "record": oapi_record, "reused": reused, "outputs": outputs}


def generate():
    state = Path(os.environ["LIVE_STATE"])
    with (state / "generate.lock").open("w") as lock, tempfile.TemporaryDirectory() as tmp:
        fcntl.flock(lock, fcntl.LOCK_EX)
        applied = state / "applied"
        if check_schema() != applied.read_bytes():
            raise SystemExit(schema_status(Path("."), Path("../infra/dev/migrations.sha256"), applied))
        stage = Path(tmp)
        queries = query_inputs(Path("."))
        spec = Path("contracts/http/openapi.json")
        server = Path("internal/transport/httpapi/api.gen.go")
        client = Path("../packages/api-client/src/generated/api.generated.ts")
        sqlc = os.environ["BTHWANI_SQLC"]
        sqlc_plan = ensure_sqlc_generated(state, stage, sqlc, queries)
        oapi_plan = ensure_openapi_generated(
            state, stage, os.environ["BTHWANI_OAPI"], os.environ["BTHWANI_TS_OPENAPI"], spec, server, client
        )
        if sqlc_plan["reused"] and oapi_plan["reused"]:
            print("PASS reuse exact local sqlc generation inputs and outputs", flush=True)
            print("PASS reuse exact local OpenAPI generation inputs and outputs", flush=True)
            return
        if check_schema() != applied.read_bytes():
            raise SystemExit(schema_status(Path("."), Path("../infra/dev/migrations.sha256"), applied))
        if sqlc_inputs(Path("."), sqlc) != sqlc_plan["inputs"]:
            raise SystemExit("SQL generation inputs changed during pre-build; retry after the edit")
        outputs = dict(oapi_plan["outputs"])
        expected = sqlc_plan["previous"]
        if sqlc_plan["reused"]:
            if sqlc_evidence(Path("."), sqlc_plan["inputs"]) != expected:
                raise SystemExit("SQL generated outputs changed during pre-build; retry")
        else:
            generated = verify_outputs(stage)
            if generated != expected_outputs(Path(".")):
                raise SystemExit("SQL generation did not cover the original sources")
            expected = sqlc_evidence(stage, sqlc_plan["inputs"])
            outputs.update({stage / p: p for p in generated})
        for src, dst in outputs.items():
            publish_generated(src, dst)
        evidence = sqlc_evidence(Path("."), sqlc_plan["inputs"])
        if expected is None or evidence != expected:
            raise SystemExit("SQL generated outputs differ from verified generation; retry")
        if not sqlc_plan["reused"] and sqlc_plan["cacheable"]:
            candidate = stage / "sqlc-evidence"
            candidate.write_text(evidence + "\n")
            publish_generated(candidate, sqlc_plan["record"])
        elif sqlc_plan["reused"]:
            print("PASS reuse exact local sqlc generation inputs and outputs", flush=True)
        oapi_out = openapi_evidence(Path("."), oapi_plan["inputs"])
        if oapi_out is None:
            raise SystemExit("OpenAPI generated outputs missing; retry")
        if not oapi_plan["reused"]:
            candidate = stage / "openapi-evidence"
            candidate.write_text(oapi_out + "\n")
            publish_generated(candidate, oapi_plan["record"])
        else:
            print("PASS reuse exact local OpenAPI generation inputs and outputs", flush=True)


if __name__ == "__main__":
    import sys
    if sys.argv[1:] == ["--check-schema"]:
        state = Path(os.environ["LIVE_STATE"]) if os.environ.get("LIVE_STATE") else None
        status, message = check_schema_state(
            Path("."), Path("../infra/dev/migrations.sha256"), state / "applied" if state else None
        )
        print(message, flush=True)
        raise SystemExit(0 if status == "ok" else 2 if status in ("pending", "unrecorded") else 1)
    generate()
