#!/usr/bin/env python3
"""Inventory Git paths and revisions from local research mirrors without checkout."""
import argparse
import gzip
import json
import subprocess
from pathlib import Path


def git(repo, *args):
    return subprocess.check_output(["git", "-C", str(repo), *args])


def emit(stream, record):
    stream.write((json.dumps(record, ensure_ascii=True, separators=(",", ":")) + "\n").encode())


def kind(path):
    parts = path.lower().split("/")
    if any(p in {"node_modules", "dist", "vendor", "coverage"} for p in parts):
        return "generated-or-vendor"
    if any(p in {"test", "tests", "__tests__", "fixtures"} for p in parts) or ".test." in path:
        return "test"
    if path.endswith((".md", ".mdx", ".rst")) or "docs" in parts:
        return "documentation"
    if path.endswith((".tsx", ".jsx", ".css", ".scss")):
        return "interface"
    if path.endswith((".go", ".ts", ".js", ".py", ".sql", ".rs")):
        return "implementation"
    return "asset-or-configuration"


def candidate_owner(path):
    """Navigation hints for review, never an adoption decision."""
    parts = set(path.lower().split("/"))
    domains = {
        "wallet": "finance", "wlt": "finance", "financialhandoff": "finance",
        "catalog": "catalog", "catalogue": "catalog", "inventory": "inventory",
        "cart-checkout": "commerce", "multi-store-checkout": "commerce",
        "orders": "commerce", "order-management": "commerce",
        "captain-operations": "fulfillment", "dispatch": "fulfillment",
        "store-discovery": "discovery", "home-discovery": "discovery",
        "identity": "identity", "auth": "identity", "notifications": "notifications",
        "transport": "mobility", "logistics": "logistics", "support": "support",
        "promotions": "promotions", "marketing": "content", "location-core": "geography",
    }
    # Prefer the most specific recognized directory.
    for part in reversed(path.lower().split("/")[:-1]):
        if part in domains:
            return "backend/internal/modules/" + domains[part]
    roles = {
        "app-client": "customer", "customer": "customer",
        "app-partner": "merchant", "merchant": "merchant", "app-captain": "captain",
        "captain": "captain", "control-panel": "operator",
    }
    for part in path.lower().split("/")[:-1]:
        if part in roles:
            return "apps/" + roles[part] + "/src/features"
    return None


def inventory(stream, name, repo):
    refs = git(repo, "for-each-ref", "--format=%(refname)%09%(objectname)").decode().splitlines()
    for ref in refs:
        refname, oid = ref.split("\t")
        emit(stream, ["ref", name, refname, oid])
    raw = git(repo, "log", "--all", "--format=COMMIT%x09%H%x09%T%x09%P",
              "--raw", "--no-abbrev", "--no-renames", "--root", "--diff-merges=first-parent", "-z")
    fields = iter(raw.split(b"\0"))
    commit = None
    for field in fields:
        field = field.lstrip(b"\n")
        if field.startswith(b"COMMIT\t"):
            _, commit, tree, parents = field.decode().split("\t")
            emit(stream, ["commit", name, commit, tree, parents.split()])
        elif field.startswith(b":"):
            old_mode, new_mode, old, new, status = field[1:].decode().split()
            path = next(fields).decode("utf-8", "surrogateescape")
            emit(stream, ["change", name, commit, path, old, new, status,
                          old_mode, new_mode, kind(path), "inventoried", candidate_owner(path)])
        elif field:
            raise ValueError("Unexpected Git record")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--suite", type=Path, required=True)
    parser.add_argument("--samrim", type=Path, required=True)
    parser.add_argument("--target", type=Path, default=Path.cwd())
    parser.add_argument("--target-revision", default="HEAD")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    with args.output.open("wb") as output, gzip.GzipFile(fileobj=output, mode="wb", mtime=0, filename="") as stream:
        emit(stream, ["format", 1, "Git path metadata only; inventoried does not mean reviewed"])
        for name, repo in (("bthwani-suite-next", args.suite), ("samrim", args.samrim)):
            inventory(stream, name, repo)
        target_head = git(args.target, "rev-parse", "--verify", args.target_revision + "^{commit}").decode().strip()
        emit(stream, ["target", target_head])
        for entry in git(args.target, "ls-tree", "-r", "-z", target_head).split(b"\0"):
            if not entry:
                continue
            metadata, path = entry.split(b"\t", 1)
            mode, _, oid = metadata.decode().split()
            path = path.decode("utf-8", "surrogateescape")
            emit(stream, ["target-path", path, oid, mode, kind(path), "inventoried"])


if __name__ == "__main__":
    main()
