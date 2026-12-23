"""Prepare a disposable SQL schema view for sqlc's ALTER FUNCTION RENAME limitation."""
from pathlib import Path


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
