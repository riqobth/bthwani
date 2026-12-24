"""Stage canonical SQL inputs for sqlc without changing migration history."""
from pathlib import Path
import shutil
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
    migration = Path(stage) / "database/migrations/00224_catalogue_import_updates.sql"
    if not migration.exists():
        return
    source = migration.read_text()
    declaration = "CREATE FUNCTION catalog.valid_offer_import_commands(commands jsonb)"
    if source.count(declaration) != 1:
        raise ValueError("Recheck the sqlc compatibility view for migration 224.")
    # PostgreSQL executes the original migration. sqlc retains the renamed
    # function in its catalog, so allow its parser to replace that old entry.
    migration.write_text(source.replace(declaration, declaration.replace("CREATE FUNCTION", "CREATE OR REPLACE FUNCTION")))
