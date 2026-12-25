"""Stage canonical SQL inputs for sqlc without changing migration history."""
from pathlib import Path
import shutil
import re
import subprocess


def stage_sqlc_inputs(base, stage, queries):
    """Copy the complete sqlc inputs into a disposable directory."""
    base, stage = Path(base), Path(stage)
    shutil.copytree(base / "database/migrations", stage / "database/migrations")
    for query in queries:
        relative = Path(query).relative_to(base)
        destination = stage / relative
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(base / relative, destination)
    shutil.copy(base / "sqlc.yaml", stage)


def generate_staged_sqlc(stage, sqlc):
    """Run sqlc against the compatibility view of an already staged schema."""
    prepare_sqlc_schema(stage)
    subprocess.run([sqlc, "generate"], cwd=stage, check=True)


def prepare_sqlc_schema(stage):
    migrations = Path(stage) / "database/migrations"
    migration = migrations / "00224_catalogue_import_updates.sql"
    if migration.exists():
        source = migration.read_text()
        declaration = "CREATE FUNCTION catalog.valid_offer_import_commands(commands jsonb)"
        if source.count(declaration) != 1:
            raise ValueError("Recheck the sqlc compatibility view for migration 224.")
        # sqlc retains renamed functions in its catalog. Only the staged
        # parser input is normalized; PostgreSQL executes the original SQL.
        migration.write_text(source.replace(declaration, declaration.replace("CREATE FUNCTION", "CREATE OR REPLACE FUNCTION")))

    measured = migrations / "00287_measured_sale_quantities.sql"
    if not measured.exists():
        return
    source = measured.read_text()
    renamed = re.findall(r"ALTER FUNCTION\s+([a-z_]+\.[a-z_]+)\([^;]*?\)\s*RENAME TO\s+[a-z_]+\s*;", source, re.S)
    if not renamed or len(renamed) != len(set(renamed)):
        raise ValueError("Recheck the sqlc compatibility view for migration 287.")
    for name in renamed:
        declaration = "CREATE FUNCTION " + name + "("
        if source.count(declaration) != 1:
            raise ValueError("Recheck the sqlc replacement for " + name)
        source = source.replace(declaration, "CREATE OR REPLACE FUNCTION " + name + "(")
    measured.write_text(source)

    procurement = migrations / "00305_measured_procurement.sql"
    if procurement.exists():
        source = procurement.read_text()
        for name in ("purchase_order_page", "purchase_lot_page", "purchase_rejection_page", "purchase_receipt_page"):
            declaration = "CREATE FUNCTION inventory." + name + "("
            if source.count(declaration) != 1:
                raise ValueError("Recheck the sqlc replacement for " + name)
            source = source.replace(declaration, "CREATE OR REPLACE FUNCTION inventory." + name + "(")
        procurement.write_text(source)
