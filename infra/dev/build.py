"""Air pre-build. Validate the active schema and stage generated bindings first."""
import fcntl
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

from sql_sources import query_sources, expected_outputs, verify_outputs


def check_schema(base=Path("."), manifest=Path("../infra/dev/migrations.sha256")):
    import hashlib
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
        subprocess.run([os.environ["BTHWANI_SQLC"], "generate"], cwd=stage, check=True)
        subprocess.run([os.environ["BTHWANI_OAPI"], "-generate", "types,std-http-server,spec",
                        "-package", "httpapi", "-o", stage / server.name, spec], check=True)
        subprocess.run([os.environ["BTHWANI_TS_OPENAPI"], spec, "-o", stage / client.name], check=True)
        outputs = {stage / server.name: server, stage / client.name: client}
        generated = verify_outputs(stage)
        if generated != expected_outputs(Path(".")):
            raise SystemExit("SQL generation did not cover the original sources")
        outputs.update({stage / p: p for p in generated})
        for src, dst in outputs.items():
            publish_generated(src, dst)


if __name__ == "__main__":
    generate()
