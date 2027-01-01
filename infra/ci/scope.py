"""Select Product CI responsibilities from the complete set of changed paths."""
import os
import subprocess

SCOPES = ("tooling", "backend", "database", "frontend", "typecheck", "contracts")
HTTP_CONTRACT = "backend/contracts/http/openapi.json"
HTTP_BINDINGS = {
    HTTP_CONTRACT,
    "backend/internal/transport/httpapi/api.gen.go",
    "packages/api-client/src/generated/api.generated.ts",
    "packages/api-client/package.json",
    "tools/check-openapi-bindings.py",
}
DOCUMENTS = {"README.md", "AGENTS.md", "SECURITY.md", "THIRD_PARTY_NOTICES.md"}
SHARED_INPUTS = {
    "package.json", "pnpm-lock.yaml", "pnpm-workspace.yaml", "nx.json", "biome.json",
    "dev", "infra/ci/scope.py", "infra/ci/gate.py",
    "tools/ci-coverage.py", "sonar-project.properties",
}
SQL_GENERATION = {
    "tools/generate-sqlc.py",
    "infra/dev/sql_sources.py",
}
DATABASE_VERIFICATION = {"tools/verify-database.py"}


def select_scopes(event, requested, paths):
    if event == "workflow_dispatch":
        if requested == "full":
            return set(SCOPES)
        if requested not in SCOPES:
            raise ValueError("Unknown workflow scope")
        return {requested}
    if event in {"push", "merge_group"}:
        return set(SCOPES)
    if event != "pull_request":
        raise ValueError("Unknown workflow event")
    if not paths:
        return set(SCOPES)

    selected = set()
    for path in paths:
        if path in HTTP_BINDINGS:
            selected.add("contracts")
        if path in SHARED_INPUTS or path.startswith(".github/"):
            return set(SCOPES)
        if path in DOCUMENTS or path.startswith("docs/"):
            # The documentation workflow runs independently on every event.
            continue
        if path in {"infra/ci/test_scope.py", "infra/ci/test_gate.py"}:
            selected.add("tooling")
        elif path in SQL_GENERATION:
            selected.update(("tooling", "backend", "database"))
        elif path in DATABASE_VERIFICATION:
            selected.update(("tooling", "database"))
        elif path.startswith("backend/"):
            selected.add("backend")
            if (path.startswith("backend/database/migrations/") or path in {"backend/database/migrations.sha256", "backend/sqlc.yaml"}
                    or "/internal/queries/" in path or ("/testdata/" in path and path.endswith(".sql"))):
                selected.add("database")
            if path == HTTP_CONTRACT:
                selected.add("frontend")
        elif path.startswith(("apps/", "packages/")):
            selected.add("frontend")
        elif path.startswith("tools/locked-migrate/"):
            selected.update(("tooling", "backend", "database"))
        elif path.startswith("infra/dev/"):
            selected.add("tooling")
            if path.startswith(("infra/dev/gateway/", "infra/dev/local-bridge/")) or path == "infra/dev/identity/mail-sink.go":
                selected.add("backend")
            if (path.startswith("infra/dev/demo/") and path.endswith(".sql") or
                    path in {"infra/dev/build.py", "infra/dev/synthetic_accounts.py",
                             "infra/dev/live.py", "infra/dev/verify-market.py"}):
                selected.add("database")
            if path == "infra/dev/check-workspace.cjs":
                selected.add("frontend")
        elif path.startswith("tools/"):
            selected.add("tooling")
        else:
            # New build inputs must never silently bypass verification.
            return set(SCOPES)
    return selected


def main():
    event = os.environ["EVENT_NAME"]
    base = os.environ.get("PR_BASE", "")
    paths = []
    if event == "pull_request":
        if not base:
            raise ValueError("Pull request base is required")
        paths = subprocess.check_output(
            ["git", "diff", "--name-only", "--no-renames", "-z", base + "...HEAD", "--"], text=True
        ).split("\0")
        paths = [path for path in paths if path]
    selected = select_scopes(event, os.environ.get("INPUT_SCOPE", "full"), paths)
    for scope in SCOPES:
        print(f"run_{scope}={str(scope in selected).lower()}")


if __name__ == "__main__":
    main()
