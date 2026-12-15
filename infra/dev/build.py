"""Air pre-build. Validate the active schema and stage generated bindings first."""
import fcntl
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

from sql_sources import query_sources, expected_outputs, verify_outputs


def check_schema(base=Path("."), manifest=Path("../infra/dev/migrations.sha256")):
    source = manifest.read_bytes()
    entries = [line.split() for line in source.decode().splitlines()]
    expected = [name for _, name in entries]
    if sorted(str(p.relative_to(base)) for p in (base / "database/migrations").glob("*.sql")) != expected:
        raise SystemExit("Migration set changed. Review and qualify it before live activation.")
    for digest, name in entries:
        if hashlib.sha256((base / name).read_bytes()).hexdigest() != digest:
            raise SystemExit(f"Unqualified migration change in {name}")
    return source


def schema_status(base, manifest, applied):
    """Report recorded compatibility without performing migrations or claiming DB health."""
    try:
        schema = check_schema(base, manifest)
        if not applied.exists():
            return "schema activation not recorded; qualify migrations before ./dev live up"
        recorded = applied.read_bytes()
        if recorded == schema:
            return "schema manifest matches recorded activation"
        if schema.startswith(recorded):
            return "schema activation pending; qualify new migrations before ./dev live up"
        return "applied migration history differs; restore original applied files"
    except SystemExit as error:
        return "schema validation blocked: " + str(error)
    except (OSError, ValueError, UnicodeError):
        return "schema manifest or activation record unreadable; inspect local inputs"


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
    expected = {
        f"    schema: database/migrations\n    queries: {query.relative_to(base).as_posix()}\n"
        f"    gen:\n      go:\n        package: queries\n"
        f"        out: {query.parent.relative_to(base).as_posix()}\n"
        "        sql_package: pgx/v5\n        omit_unused_structs: true\n"
        for query in query_sources(base)
    }
    return blocks[0] == "" and len(blocks) == len(expected) + 1 and set(blocks[1:]) == expected


def sqlc_inputs(base, executable):
    base = Path(base)
    paths = [base / "sqlc.yaml", *query_sources(base),
             *(p for p in (base / "database").rglob("*") if p.is_file())]
    return digest_files([
        *((p.relative_to(base).as_posix(), p) for p in paths),
        ("@sqlc", Path(executable)),
        ("@build.py", Path(__file__)),
        ("@sql_sources.py", Path(__file__).with_name("sql_sources.py")),
    ])


def sqlc_evidence(base, inputs):
    """Missing, changed or unexpected output cannot qualify a cache hit."""
    base = Path(base)
    try:
        outputs = verify_outputs(base)
        return inputs + ":" + digest_files([(p.as_posix(), base / p) for p in outputs])
    except (OSError, ValueError):
        return None


def recorded_sqlc_evidence(path):
    try:
        return path.read_text().strip()
    except (OSError, UnicodeError):
        return None


def generate():
    state = Path(os.environ["LIVE_STATE"])
    with (state / "generate.lock").open("w") as lock, tempfile.TemporaryDirectory() as tmp:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if check_schema() != (state / "applied").read_bytes():
            raise SystemExit("Schema changed. Run ./dev live up before activation.")
        stage = Path(tmp)
        queries = query_sources(Path("."))
        spec = Path("contracts/http/openapi.json")
        server = Path("internal/transport/httpapi/api.gen.go")
        client = Path("../packages/api-client/src/generated/api.generated.ts")
        shutil.copytree("database", stage / "database")
        for query in queries:
            (stage / query.parent).mkdir(parents=True, exist_ok=True)
            shutil.copy2(query, stage / query)
        shutil.copy("sqlc.yaml", stage)
        subprocess.run(["go", "run", "-mod=readonly", "./cmd/validate-contract", spec], check=True)
        sqlc = os.environ["BTHWANI_SQLC"]
        inputs = sqlc_inputs(stage, sqlc)
        record = state / "sqlc-evidence"
        cacheable = cacheable_sqlc_config(stage)
        previous = sqlc_evidence(Path("."), inputs)
        reuse_sqlc = cacheable and previous is not None and previous == recorded_sqlc_evidence(record)
        if not reuse_sqlc:
            subprocess.run([sqlc, "generate"], cwd=stage, check=True)
        subprocess.run([os.environ["BTHWANI_OAPI"], "-generate", "types,std-http-server,spec",
                        "-package", "httpapi", "-o", stage / server.name, spec], check=True)
        subprocess.run([os.environ["BTHWANI_TS_OPENAPI"], spec, "-o", stage / client.name], check=True)
        outputs = {stage / server.name: server, stage / client.name: client}
        if check_schema() != (state / "applied").read_bytes():
            raise SystemExit("Schema changed. Run ./dev live up before activation.")
        if sqlc_inputs(Path("."), sqlc) != inputs:
            raise SystemExit("SQL generation inputs changed during pre-build; retry after the edit")
        expected = previous
        if reuse_sqlc:
            if sqlc_evidence(Path("."), inputs) != expected:
                raise SystemExit("SQL generated outputs changed during pre-build; retry")
        else:
            generated = verify_outputs(stage)
            if generated != expected_outputs(Path(".")):
                raise SystemExit("SQL generation did not cover the original sources")
            expected = sqlc_evidence(stage, inputs)
            outputs.update({stage / p: p for p in generated})
        for src, dst in outputs.items():
            publish_generated(src, dst)
        evidence = sqlc_evidence(Path("."), inputs)
        if expected is None or evidence != expected:
            raise SystemExit("SQL generated outputs differ from verified generation; retry")
        if not reuse_sqlc and cacheable:
            candidate = stage / "sqlc-evidence"
            candidate.write_text(evidence + "\n")
            publish_generated(candidate, record)
        elif reuse_sqlc:
            print("PASS reuse exact local sqlc generation inputs and outputs", flush=True)


if __name__ == "__main__":
    generate()
