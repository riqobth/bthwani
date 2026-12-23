#!/usr/bin/env python3
"""Generate sqlc bindings with a parser-only view of the function rename in v224."""
import os
from pathlib import Path
import shutil
import sys
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
backend = root / "backend"
sys.path.insert(0, str(root / "infra/dev"))
from sqlc_schema import prepare_sqlc_schema
sqlc = os.environ.get("SQLC") or shutil.which("sqlc")
if not sqlc:
    raise SystemExit("Set SQLC to the qualified sqlc executable or add it to PATH.")

with tempfile.TemporaryDirectory(prefix="bthwani-sqlc-") as temporary:
    shadow = Path(temporary)
    (shadow / "sqlc.yaml").write_bytes((backend / "sqlc.yaml").read_bytes())
    (shadow / "internal").symlink_to(backend / "internal", target_is_directory=True)
    migrations = shadow / "database" / "migrations"
    migrations.mkdir(parents=True)
    for source in (backend / "database" / "migrations").iterdir():
        destination = migrations / source.name
        if source.name == "00224_catalogue_import_updates.sql":
            shutil.copyfile(source, destination)
        else:
            destination.symlink_to(source)
    prepare_sqlc_schema(shadow)
    subprocess.run([sqlc, "generate", "-f", str(shadow / "sqlc.yaml")], cwd=shadow, check=True)
