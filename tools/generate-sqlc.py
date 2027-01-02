#!/usr/bin/env python3
"""Generate sqlc bindings using the same isolated schema as live development."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[1]
backend = root / "backend"
sys.path.insert(0, str(root / "infra/dev"))
from build import publish_generated
from sql_sources import expected_outputs, query_inputs, verify_outputs, stage_sqlc_inputs, check_sqlc_version

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--check", action="store_true", help="compare generated bindings without changing sources")
args = parser.parse_args()

version = (backend / "sqlc-version").read_text().strip()
pinned = Path.home() / f".local/share/bthwani/toolchain/sqlc-{version}/sqlc"
candidate = os.environ.get("SQLC") or os.environ.get("BTHWANI_SQLC") or (
    str(pinned) if pinned.is_file() else "sqlc"
)
sqlc = shutil.which(candidate)
if not sqlc:
    raise SystemExit(f"Install sqlc v{version} or set SQLC to its executable.")
check_sqlc_version(backend, sqlc)

with tempfile.TemporaryDirectory(prefix="bthwani-sqlc-") as temporary:
    shadow = Path(temporary)
    stage_sqlc_inputs(backend, shadow, query_inputs(backend))
    subprocess.run([str(Path(sqlc).resolve()), "generate"], cwd=shadow, check=True)
    generated = verify_outputs(shadow)
    if generated != expected_outputs(backend):
        raise SystemExit("SQL generation did not cover the original sources.")
    if args.check:
        verify_outputs(backend)
        changed = [str(output) for output in sorted(generated)
                   if (shadow / output).read_bytes() != (backend / output).read_bytes()]
        if changed:
            raise SystemExit("Stale sqlc bindings: " + ", ".join(changed))
        print(f"PASS {len(generated)} sqlc bindings match canonical SQL")
        raise SystemExit(0)
    for output in sorted(generated):
        publish_generated(shadow / output, backend / output)
    verify_outputs(backend)
