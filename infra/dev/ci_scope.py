"""Select compilation and static checks for the product workflow."""
import os
import subprocess

SCOPES = ("tooling", "backend", "database", "frontend", "typecheck")
HTTP_CONTRACT = "backend/contracts/http/openapi.json"


def select_scopes(event, requested, paths):
    if event == "workflow_dispatch":
        if requested == "full":
            return set(SCOPES)
        if requested not in SCOPES:
            raise ValueError("Unknown workflow scope")
        return {requested}
    if event == "push":
        return set(SCOPES)
    if event != "pull_request":
        raise ValueError("Unknown workflow event")
    if not paths:
        return set(SCOPES)
    selected = set()
    for path in paths:
        if path.startswith(("backend/", "tools/locked-migrate/", "infra/dev/gateway/")):
            selected.add("backend")
        if path.startswith(("backend/database/migrations/", "tools/locked-migrate/")) or path == "infra/dev/migrations.sha256":
            selected.add("database")
        if path.startswith(("apps/", "packages/")) or path in (
            HTTP_CONTRACT, "package.json", "pnpm-lock.yaml", "pnpm-workspace.yaml", "nx.json", "biome.json"
        ):
            selected.add("frontend")
        if path.startswith(("infra/dev/", "tools/", ".github/")) or path == "dev":
            selected.add("tooling")
        if path in ("package.json", "pnpm-lock.yaml", "pnpm-workspace.yaml", "dev", ".github/workflows/product.yml"):
            selected.update(SCOPES)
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
