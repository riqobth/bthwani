#!/usr/bin/env python3
"""Generate sqlc bindings using the same isolated schema as live development."""
import argparse
import os
from pathlib import Path
import shutil
import sys
import tempfile

root = Path(__file__).resolve().parents[1]
backend = root / "backend"
sys.path.insert(0, str(root / "infra/dev"))
from build import publish_generated
from sql_sources import expected_outputs, query_inputs, verify_outputs
from sqlc_schema import generate_staged_sqlc, stage_sqlc_inputs

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--check", action="store_true", help="compare generated bindings without changing sources")
args = parser.parse_args()

sqlc = shutil.which(os.environ.get("SQLC") or "sqlc")
if not sqlc:
    raise SystemExit("Set SQLC to the qualified sqlc executable or add it to PATH.")

with tempfile.TemporaryDirectory(prefix="bthwani-sqlc-") as temporary:
    shadow = Path(temporary)
    stage_sqlc_inputs(backend, shadow, query_inputs(backend))
    generate_staged_sqlc(shadow, str(Path(sqlc).resolve()))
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
