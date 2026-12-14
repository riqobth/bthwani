"""Air pre-build. Validate the active schema and stage generated bindings first."""
import fcntl
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


def check_schema():
    manifest = Path("../infra/dev/migrations.sha256")
    expected = [line.split()[1] for line in manifest.read_text().splitlines()]
    if sorted(map(str, Path("database/migrations").glob("*.sql"))) != expected:
        raise SystemExit("Migration set changed. Review and qualify it before live activation.")
    subprocess.run(["sha256sum", "--check", "--quiet", manifest], check=True)
    return manifest.read_bytes()


def generate():
    state = Path(os.environ["LIVE_STATE"])
    with (state / "generate.lock").open("w") as lock, tempfile.TemporaryDirectory() as tmp:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if check_schema() != (state / "applied").read_bytes():
            raise SystemExit("Schema changed. Run ./dev live up before activation.")
        stage = Path(tmp)
        queries = Path("internal/modules/merchants/queries")
        spec = Path("contracts/http/openapi.json")
        server = Path("internal/transport/httpapi/api.gen.go")
        client = Path("../apps/merchant/src/api.generated.ts")
        shutil.copytree("database", stage / "database")
        (stage / queries).mkdir(parents=True)
        shutil.copy(queries / "query.sql", stage / queries)
        shutil.copy("sqlc.yaml", stage)
        subprocess.run(["go", "run", "-mod=readonly", "./cmd/validate-contract", spec], check=True)
        subprocess.run([os.environ["BTHWANI_SQLC"], "generate"], cwd=stage, check=True)
        subprocess.run([os.environ["BTHWANI_OAPI"], "-generate", "types,std-http-server,spec",
                        "-package", "httpapi", "-o", stage / server.name, spec], check=True)
        subprocess.run([os.environ["BTHWANI_TS_OPENAPI"], spec, "-o", stage / client.name], check=True)
        outputs = {stage / server.name: server, stage / client.name: client}
        outputs.update({p: queries / p.name for p in (stage / queries).glob("*.go")})
        for src, dst in outputs.items():
            if not dst.exists() or dst.read_bytes() != src.read_bytes():
                with tempfile.NamedTemporaryFile(dir=dst.parent, delete=False) as f:
                    f.write(src.read_bytes())
                os.chmod(f.name, 0o644)
                os.replace(f.name, dst)


if __name__ == "__main__":
    generate()
