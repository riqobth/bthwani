"""Manage migration manifests and discover domain-owned sqlc inputs and outputs."""
import hashlib
from pathlib import Path
import re
import shutil
import subprocess
import tempfile


def check_sqlc_version(base, executable):
    """Reject generators that would change the project's committed bindings."""
    version = (Path(base) / "sqlc-version").read_text().strip()
    actual = subprocess.check_output([executable, "version"], text=True).strip()
    if actual != f"v{version}":
        raise SystemExit(f"sqlc {actual} does not match project version v{version}.")


WRITES = re.compile(
    r"\b(?:INSERT\s+INTO|DELETE\s+FROM)\s+([a-z_]\w*(?:\.[a-z_]\w*)?)"
    r"|\bUPDATE\s+([a-z_]\w*(?:\.[a-z_]\w*)?)(?:\s+(?:AS\s+)?(?!SET\b)[a-z_]\w*)?\s+SET\b",
    re.IGNORECASE,
)


def check_sql_writes(source, owner, location):
    """Require explicit writes to stay in the owning schema."""
    body = re.sub(r"--[^\n]*|'(?:''|[^'])*'", " ", source)
    if re.search(r"\b(?:EXECUTE|TRUNCATE|MERGE|COPY)\b", body, re.IGNORECASE):
        raise ValueError(f"Unreviewed SQL write mechanism in {location}")
    for write in WRITES.finditer(body):
        table = write[1] or write[2]
        if "." not in table or table.split(".", 1)[0].lower() != owner.lower():
            raise ValueError(f"{location} writes {table}. Call the owning domain's routine.")


def check_write_ownership(migrations):
    """Require SQL routines to write only tables in their own domain schema."""
    functions = re.compile(
        r"(?m)^CREATE FUNCTION (\w+)\.(\w+)\s*\([\s\S]*?^-- [+]goose StatementEnd"
    )
    for path in sorted(Path(migrations).glob("*.sql")):
        source = path.read_text()
        for function in functions.finditer(source):
            check_sql_writes(function[0], function[1], f"{function[1]}.{function[2]} ({path.name})")


def check_query_ownership(backend):
    """Apply the same ownership boundary to sqlc query sources."""
    for path in sorted((Path(backend) / "internal/modules").glob("*/internal/queries/*.sql")):
        owner = path.relative_to(Path(backend) / "internal/modules").parts[0]
        check_sql_writes(path.read_text(), owner, str(path))


def check_trigger_ownership(migrations):
    """Keep trigger definitions with the schema owning the affected table."""
    header = re.compile(r"(?m)^CREATE (?:CONSTRAINT )?TRIGGER\s+\w+", re.IGNORECASE)
    target_on = re.compile(r"\bON\s+(\w+)\.", re.IGNORECASE)
    for path in sorted(Path(migrations).glob("*.sql")):
        source = path.read_text()
        for match in header.finditer(source):
            end = source.find(";", match.end())
            statement = source[match.end() : len(source) if end == -1 else end]
            on_match = target_on.search(statement)
            if not on_match:
                continue
            table_schema = on_match[1]
            if not re.fullmatch(rf"\d+_triggers_{re.escape(table_schema)}\.sql", path.name, re.IGNORECASE):
                raise ValueError(f"Trigger on {table_schema} belongs in its domain's trigger migration: {path.name}")


def check_definition_ownership(migrations):
    """Keep schema objects and table changes in the owning domain's migration."""
    definitions = re.compile(
        r"(?im)^CREATE (?:OR REPLACE )?(?:MATERIALIZED )?(?:TABLE|VIEW|SEQUENCE|TYPE|FUNCTION)"
        r"(?: IF NOT EXISTS)?\s+(\w+)\."
        r"|^CREATE (?:UNIQUE )?INDEX\s+[^;]*?\bON\s+(\w+)\."
        r"|^ALTER TABLE\s+(?:ONLY\s+)?(\w+)\."
    )
    for path in sorted(Path(migrations).glob("*.sql")):
        parts = path.stem.split("_")
        for definition in definitions.finditer(path.read_text()):
            if parts[1:3] == ["foreign", "keys"]:
                owner = parts[3]
            elif parts[1] in ("constraints", "triggers"):
                owner = parts[2]
            else:
                owner = parts[1]
            target = next(value for value in definition.groups() if value)
            if target.lower() != owner.lower():
                raise ValueError(f"{target} definition belongs in its domain's migration: {path.name}")


def check_function_privileges(migrations):
    """Require each function's privileges directly after its definition."""
    definition = re.compile(
        r"(?m)^-- [+]goose StatementBegin\nCREATE (?:OR REPLACE )?FUNCTION ([\w.]+)[(]([\s\S]*?)[)] RETURNS"
        r"[\s\S]*?^-- [+]goose StatementEnd\n"
    )
    privileges = re.compile(
        r"REVOKE ALL ON FUNCTION ([\w.]+)[(]([^\n]*)[)] FROM PUBLIC;\n"
        r"(?:GRANT ALL ON FUNCTION ([\w.]+)[(]([^\n]*)[)] TO scope_runtime;\n)?"
    )
    for path in sorted(Path(migrations).glob("*.sql")):
        source = path.read_text()
        definitions = list(definition.finditer(source))
        if len(definitions) != len(re.findall(r"(?m)^CREATE (?:OR REPLACE )?FUNCTION\b", source)):
            raise ValueError(f"Function definition outside a Goose statement in {path.name}")
        revokes = grants = 0
        for function in definitions:
            access = privileges.match(source, function.end())
            arguments = ",".join(part.split(" DEFAULT ", 1)[0].rstrip() for part in function[2].split(",")) if function[2].strip() else ""
            if not access or (access[1], access[2]) != (function[1], arguments):
                raise ValueError(f"Missing or mismatched adjacent privileges for {function[1]} in {path.name}")
            if access[3] and (access[3], access[4]) != (access[1], access[2]):
                raise ValueError(f"Mismatched runtime grant for {function[1]} in {path.name}")
            revokes += 1
            grants += bool(access[3])
        if revokes != len(re.findall(r"(?m)^REVOKE .* ON FUNCTION\b", source)) or grants != len(
            re.findall(r"(?m)^GRANT .* ON FUNCTION\b", source)
        ):
            raise ValueError(f"Detached function privileges in {path.name}")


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


def check_schema(base=Path("."), manifest=Path("database/migrations.sha256")):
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
    check_write_ownership(base / "database/migrations")
    check_trigger_ownership(base / "database/migrations")
    check_definition_ownership(base / "database/migrations")
    check_query_ownership(base)
    return source


def check_schema_state(base=Path("."), manifest=Path("database/migrations.sha256"), applied=None):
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


def query_sources(backend):
    base = Path(backend)
    public = list(base.glob("internal/modules/*/queries/query.sql"))
    if public:
        raise ValueError("Domain SQL query sources must be private")
    paths = sorted(base.glob("internal/modules/*/internal/queries/query.sql"))
    if not paths:
        raise ValueError("No domain SQL query sources")
    return paths


def query_inputs(backend):
    """Include supplementary SQL files owned by each query package."""
    return sorted({sql for source in query_sources(backend)
                   for sql in source.parent.glob("*.sql") if sql.is_file()})


def expected_outputs(backend):
    base = Path(backend)
    sources = query_inputs(base)
    return ({p.parent.relative_to(base) / (p.name + ".go") for p in sources} |
            {p.parent.relative_to(base) / name
             for p in query_sources(base) for name in ("db.go", "models.go")})


def verify_outputs(backend):
    base = Path(backend)
    expected = expected_outputs(base)
    actual = {p.relative_to(base) for p in [*base.glob("internal/modules/*/queries/*.go"),
                        *base.glob("internal/modules/*/internal/queries/*.go")]
              if p.read_bytes().startswith(b"// Code generated by sqlc. DO NOT EDIT.")}
    if actual != expected:
        missing = ", ".join(map(str, sorted(expected - actual)))
        unexpected = ", ".join(map(str, sorted(actual - expected)))
        raise ValueError(f"SQL generated output inventory mismatch; missing: {missing}; unexpected: {unexpected}")
    return expected


def stage_sqlc_inputs(base, stage, queries):
    """Copy the canonical inputs to a disposable sqlc workspace."""
    base, stage = Path(base), Path(stage)
    shutil.copytree(base / "database/migrations", stage / "database/migrations")
    for query in queries:
        relative = Path(query).relative_to(base)
        destination = stage / relative
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(base / relative, destination)
    shutil.copy(base / "sqlc.yaml", stage)
