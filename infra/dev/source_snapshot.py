"""Select current product sources, including non-ignored local additions."""
import os
from pathlib import Path
import subprocess

INPUTS = (
    "package.json", "pnpm-workspace.yaml", "pnpm-lock.yaml", "dev",
    "apps", "packages", "backend", "infra/dev/identity", "infra/dev/gateway",
    "infra/dev/expo-native-config.cjs",
    "infra/dev/client-tests.json",
    "infra/dev/check-workspace.cjs", "infra/dev/check-workspace.test.cjs",
    "infra/dev/build.py", "infra/dev/sql_sources.py", "infra/dev/sqlc_schema.py",
    "tests/journeys", "postman/collections", "tools/locked-migrate", "tools/generate-sqlc.py",
)


def source_files(root):
    root = Path(root).resolve()
    result = subprocess.check_output(
        ["git", "-C", str(root), "ls-files", "-z", "--cached", "--others",
         "--exclude-standard", "--", *INPUTS],
    )
    files = []
    for name in sorted(set(os.fsdecode(p) for p in result.split(b"\0") if p)):
        path = root / name
        if path.is_symlink() or not path.resolve().is_relative_to(root):
            raise ValueError("Source snapshot requires regular files within the product")
        # A tracked deletion in the working copy is intentional local work.
        if not path.exists():
            continue
        if not path.is_file():
            raise ValueError("Source snapshot requires regular files")
        files.append(Path(name))
    if not set(map(Path, INPUTS[:4])).issubset(files):
        raise ValueError("Missing required source snapshot inputs")
    return files
