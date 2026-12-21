"""Compute conservative SHA-256 input fingerprints for runtime browser journeys.

A journey may reuse a prior passing record only when every tracked shared input,
every tracked owner file matched by runtime_journeys.JOURNEYS, and the runtime
environment identity match byte-for-byte. Missing, corrupt, or mismatched cache
entries always force a fresh execution.
"""

from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile

from runtime_journeys import JOURNEYS

ROOT = Path(__file__).resolve().parents[2]
JOURNEY_OWNERS = dict(JOURNEYS)
DEFAULT_CACHE_DIR = ROOT / ".cache" / "bthwani-journeys"


def resolve_cache_path(raw: str, allowed_roots: tuple[Path, ...] | None = None) -> Path:
    if not raw or "\0" in raw:
        raise ValueError("Invalid cache file path")
    candidate = Path(raw)
    if ".." in candidate.parts or candidate.suffix != ".json":
        raise ValueError("Cache file must be a .json path without traversal segments")
    if candidate.is_symlink():
        raise ValueError("Cache file must not be a symlink")
    resolved = candidate.resolve(strict=False)
    roots = allowed_roots or (DEFAULT_CACHE_DIR.resolve(strict=False), Path(tempfile.gettempdir()).resolve(strict=False))
    if not any(resolved.is_relative_to(base) for base in roots):
        raise ValueError("Cache file must reside inside an allowed cache directory")
    return resolved

# Conservative shared inputs: any change here invalidates every journey entry.
SHARED_PREFIXES = (
    "backend/",
    "tools/locked-migrate/",
    "packages/",
    "tests/journeys/_shared/",
)
SHARED_FILES = frozenset((
    "package.json",
    "pnpm-lock.yaml",
    "pnpm-workspace.yaml",
    "nx.json",
    "tests/journeys/merchant-store-access/qualification/verify_dev.py",
    ".github/workflows/product.yml",
    "infra/dev/runtime_journeys.py",
    "infra/dev/journey_cache.py",
))


def is_shared_input(path: str) -> bool:
    return path in SHARED_FILES or path.startswith(SHARED_PREFIXES)


def tracked_files(root: Path = ROOT) -> list[str]:
    raw = subprocess.check_output(["git", "ls-files", "-z"], cwd=root)
    return sorted(p for p in raw.decode("utf-8", errors="surrogateescape").split("\0") if p)


def file_sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(65536), b""):
            digest.update(chunk)
    return digest.hexdigest()


def fingerprint_inputs(
    journey: str,
    files: list[str],
    hash_file,
    env_key: str = "",
) -> str:
    if journey not in JOURNEY_OWNERS:
        raise ValueError(f"Unknown journey: {journey}")
    owner_re = re.compile(JOURNEY_OWNERS[journey])
    relevant = sorted({p for p in files if is_shared_input(p) or owner_re.match(p)})
    if not relevant:
        raise ValueError(f"No inputs matched journey: {journey}")
    digest = hashlib.sha256()
    digest.update(f"v1\0journey:{journey}\0env:{env_key}\0".encode("utf-8"))
    for rel in relevant:
        digest.update(f"{rel}\0{hash_file(rel)}\0".encode("utf-8"))
    return digest.hexdigest()


def load_records(path: Path) -> dict[str, str]:
    safe = resolve_cache_path(str(path))
    if not safe.is_file():
        return {}
    try:
        data = json.loads(safe.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    if not isinstance(data, dict):
        return {}
    return {
        k: v for k, v in data.items()
        if isinstance(k, str) and k in JOURNEY_OWNERS and isinstance(v, str) and len(v) == 64
    }


def save_records(path: Path, records: dict[str, str]) -> None:
    safe = resolve_cache_path(str(path))
    safe.parent.mkdir(parents=True, exist_ok=True)
    clean = {k: records[k] for k in sorted(records) if k in JOURNEY_OWNERS}
    safe.write_text(json.dumps(clean, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def partition_cached(
    journeys: list[str],
    current: dict[str, str],
    cached: dict[str, str],
) -> tuple[list[str], list[str]]:
    run_now: list[str] = []
    reused: list[str] = []
    for name in journeys:
        if cached.get(name) and cached.get(name) == current.get(name):
            reused.append(name)
        else:
            run_now.append(name)
    return run_now, reused


def compute_all(journeys: list[str], root: Path = ROOT, env_key: str = "") -> dict[str, str]:
    files = tracked_files(root)
    cache: dict[str, str] = {}

    def hash_rel(rel: str) -> str:
        if rel not in cache:
            full = root / rel
            cache[rel] = file_sha256(full) if full.is_file() else "MISSING"
        return cache[rel]

    return {name: fingerprint_inputs(name, files, hash_rel, env_key) for name in journeys}


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="cmd", required=True)

    plan = sub.add_parser("plan", help="Show which journeys must run vs match cached passing hashes")
    plan.add_argument("--cache-file", default=str(DEFAULT_CACHE_DIR / "state.json"))
    plan.add_argument("--journeys", required=True, help="Comma-separated journey names")
    plan.add_argument("--env-key", default="")
    plan.add_argument("--format", choices=("csv", "json"), default="csv")

    rec = sub.add_parser("record", help="Record passing fingerprints for executed journeys")
    rec.add_argument("--cache-file", default=str(DEFAULT_CACHE_DIR / "state.json"))
    rec.add_argument("--journeys", required=True, help="Comma-separated journey names")
    rec.add_argument("--env-key", default="")

    args = parser.parse_args(argv)
    cache_file = resolve_cache_path(args.cache_file)
    selected = [item.strip() for item in args.journeys.split(",") if item.strip()]
    if not selected:
        if args.cmd == "plan":
            print(json.dumps({"run": [], "reused": []}) if args.format == "json" else "")
        return 0
    current = compute_all(selected, ROOT, args.env_key)
    if args.cmd == "plan":
        cached = load_records(cache_file)
        run_now, reused = partition_cached(selected, current, cached)
        if args.format == "json":
            print(json.dumps({"run": run_now, "reused": reused}, separators=(",", ":")))
        else:
            print(",".join(run_now))
        return 0
    existing = load_records(cache_file)
    existing.update(current)
    save_records(cache_file, existing)
    print(f"Recorded {len(selected)} passing journey fingerprint(s)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
