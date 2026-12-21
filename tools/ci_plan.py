"""Determine minimal, sound CI jobs for a GitHub Actions event.

Replaces inline bash regex heuristics in .github/workflows/product.yml with a
single unit-tested planner. Every ambiguous or shared input fails closed to the
full affected verification set.
"""

from __future__ import annotations

import argparse
import importlib.util
import json
import os
from pathlib import Path
import re
import subprocess
import sys

REPO_ROOT = Path(__file__).resolve().parents[1]
CONTRACT_RUNNER = REPO_ROOT / "tests" / "journeys" / "_shared" / "run_all.py"
MAX_JOURNEY_SHARDS = 4

GLOBAL_SHARED_RE = re.compile(
    r"^(?:"
    r"package\.json|"
    r"pnpm-.*\.yaml|"
    r"nx\.json|"
    r"\.github/workflows/product\.yml|"
    r"sonar-project\.properties|"
    r"dev|"
    r"backend/contracts/http/openapi\.json|"
    r"infra/dev/(?!check-fast(?:\.test)?\.cjs$|test_[^/]+\.py$)|"
    r"postman/|"
    r"\.postman/"
    r")"
)
FAST_CHECK_ONLY_RE = re.compile(r"^infra/dev/check-fast(?:\.test)?\.cjs$")
TOOL_TEST_ONLY_RE = re.compile(
    r"^(?:"
    r"tools/(?:test_)?ci_plan\.py|"
    r"tools/(?:test_)?ci_coverage_origin\.py|"
    r"infra/dev/test_[^/]+\.py"
    r")$"
)
STANDALONE_CONTRACT_RE = re.compile(
    r"^tests/journeys/(?:_shared/(?:harness|test_harness|run_all)\.py|contract/run_[a-z0-9_]+_contract\.py)$"
)
BROWSER_DRIVER_ONLY_RE = re.compile(
    r"^tests/journeys/(?:delivery/delivery|catalogue/catalogue|catalogue/customer-price|onboarding/onboarding)-browser\.cjs$"
)
BACKEND_RE = re.compile(r"^(?:backend/|tools/)")
DATABASE_RE = re.compile(r"^(?:backend/database/|tools/locked-migrate/|infra/dev/migrations\.sha256$)")
FRONTEND_RE = re.compile(r"^(?:apps/|packages/|biome\.json$)")
RUNTIME_RE = re.compile(r"^(?:apps/|packages/|backend/|tools/locked-migrate/)")

MANUAL_SCOPES = {
    "backend": dict(backend=True),
    "database": dict(database=True),
    "frontend": dict(frontend=True, build_web=True),
    "typecheck": dict(typecheck_only=True),
    "postman": dict(build_backend=True, runtime=True, postman=True),
    "browser": dict(build_backend=True, build_web=True, runtime=True, browser=True),
    "integration": dict(build_backend=True, build_web=True, runtime=True, postman=True, browser=True),
}


def _load_runtime_journeys():
    spec = importlib.util.spec_from_file_location(
        "runtime_journeys", REPO_ROOT / "infra" / "dev" / "runtime_journeys.py"
    )
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def _changed_files(base: str, head: str) -> list[str]:
    if not re.fullmatch(r"[0-9a-f]{40}", base):
        raise ValueError(f"PR base must be a full 40-char SHA, got: {base!r}")
    raw = subprocess.check_output(["git", "diff", "--name-only", "-z", f"{base}...{head}"])
    return [entry for entry in raw.decode("utf-8", errors="surrogateescape").split("\0") if entry]


def _make_plan(
    *,
    backend: bool = False,
    database: bool = False,
    frontend: bool = False,
    fast_check_only: bool = False,
    typecheck_only: bool = False,
    build_backend: bool = False,
    build_web: bool = False,
    contract_standalone: bool = False,
    runtime: bool = False,
    postman: bool = False,
    browser: bool = False,
    pr_base: str = "",
    files: list[str] | None = None,
    has_contract_runner: bool | None = None,
    max_shards: int = MAX_JOURNEY_SHARDS,
) -> dict[str, object]:
    if has_contract_runner is None:
        has_contract_runner = CONTRACT_RUNNER.is_file()

    focused: tuple[str, ...] = ()
    shards: list[dict[str, object]] = []

    if runtime:
        rj = _load_runtime_journeys()
        focused = rj.select(files if pr_base else None)
        if focused:
            browser = True
        if browser and focused:
            shards = rj.shard(focused, max_shards=max_shards)

    if runtime and browser:
        build_web = True
    if runtime or contract_standalone:
        build_backend = True
    if not has_contract_runner:
        contract_standalone = False

    schema_check = backend or database or build_backend

    return {
        "backend": backend,
        "database": database,
        "frontend": frontend,
        "fast_check_only": fast_check_only,
        "typecheck_only": typecheck_only,
        "build_backend": build_backend,
        "build_web": build_web,
        "contract_standalone": contract_standalone,
        "runtime": runtime,
        "postman": postman,
        "browser": browser,
        "focused_journeys": " ".join(focused),
        "journey_shards": json.dumps(shards, separators=(",", ":")),
        "pr_base": pr_base,
        "schema_check": schema_check,
    }


def plan(
    *,
    event: str,
    scope: str = "full",
    base: str = "",
    files: list[str] | None = None,
    has_contract_runner: bool | None = None,
    max_shards: int = MAX_JOURNEY_SHARDS,
) -> dict[str, object]:
    if event == "push" or (event == "workflow_dispatch" and scope == "full"):
        return _make_plan(
            backend=True,
            database=True,
            frontend=True,
            build_backend=True,
            build_web=True,
            contract_standalone=True,
            runtime=True,
            postman=True,
            browser=True,
            has_contract_runner=has_contract_runner,
            max_shards=max_shards,
        )

    if event == "workflow_dispatch":
        if scope not in MANUAL_SCOPES:
            raise ValueError(f"Unknown manual scope: {scope!r}")
        return _make_plan(
            **MANUAL_SCOPES[scope],
            has_contract_runner=has_contract_runner,
            max_shards=max_shards,
        )

    if files is None:
        files = []

    if not files:
        return _make_plan(
            backend=True,
            database=True,
            frontend=True,
            build_backend=True,
            build_web=True,
            contract_standalone=True,
            runtime=True,
            postman=True,
            browser=True,
            pr_base=base,
            has_contract_runner=has_contract_runner,
            max_shards=max_shards,
        )

    if all(FAST_CHECK_ONLY_RE.match(path) for path in files):
        return _make_plan(
            frontend=True,
            fast_check_only=True,
            pr_base=base,
            files=files,
            has_contract_runner=has_contract_runner,
            max_shards=max_shards,
        )

    if all(TOOL_TEST_ONLY_RE.match(path) for path in files):
        return _make_plan(
            backend=True,
            pr_base=base,
            files=files,
            has_contract_runner=has_contract_runner,
            max_shards=max_shards,
        )

    if all(STANDALONE_CONTRACT_RE.match(path) for path in files):
        return _make_plan(
            build_backend=True,
            contract_standalone=True,
            pr_base=base,
            files=files,
            has_contract_runner=has_contract_runner,
            max_shards=max_shards,
        )

    if all(BROWSER_DRIVER_ONLY_RE.match(path) for path in files):
        return _make_plan(
            build_backend=True,
            build_web=True,
            runtime=True,
            browser=True,
            pr_base=base,
            files=files,
            has_contract_runner=has_contract_runner,
            max_shards=max_shards,
        )

    if any(GLOBAL_SHARED_RE.search(path) for path in files) or any(
        path.startswith("tests/journeys/") and not STANDALONE_CONTRACT_RE.match(path)
        for path in files
    ):
        return _make_plan(
            backend=True,
            database=True,
            frontend=True,
            build_backend=True,
            build_web=True,
            contract_standalone=True,
            runtime=True,
            postman=True,
            browser=True,
            pr_base=base,
            files=files,
            has_contract_runner=has_contract_runner,
            max_shards=max_shards,
        )

    backend = any(BACKEND_RE.search(path) for path in files)
    database = any(DATABASE_RE.search(path) for path in files)
    frontend = any(FRONTEND_RE.search(path) for path in files)
    runtime = any(RUNTIME_RE.search(path) for path in files)

    if not (backend or database or frontend or runtime):
        return _make_plan(
            backend=True,
            database=True,
            frontend=True,
            build_backend=True,
            build_web=True,
            contract_standalone=True,
            runtime=True,
            postman=True,
            browser=True,
            pr_base=base,
            files=files,
            has_contract_runner=has_contract_runner,
            max_shards=max_shards,
        )

    postman = backend or database
    browser = frontend or runtime
    if not frontend and backend:
        # Backend-only PRs default to contract/Postman without the full browser
        # bundle; _make_plan enables browser if focused journeys are affected.
        browser = False

    return _make_plan(
        backend=backend,
        database=database,
        frontend=frontend,
        build_backend=runtime,
        build_web=browser,
        contract_standalone=backend or database,
        runtime=runtime,
        postman=postman,
        browser=browser,
        pr_base=base,
        files=files,
        has_contract_runner=has_contract_runner,
        max_shards=max_shards,
    )


def _format_github_output(result: dict[str, object]) -> str:
    lines = []
    for key, value in result.items():
        if isinstance(value, bool):
            rendered = "true" if value else "false"
        else:
            rendered = str(value)
        lines.append(f"{key}={rendered}")
    return "\n".join(lines) + "\n"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--event", required=True, choices=("push", "pull_request", "workflow_dispatch"))
    parser.add_argument("--scope", default="full")
    parser.add_argument("--base", default="")
    parser.add_argument("--head", default="HEAD")
    parser.add_argument("--files", nargs="*", default=None)
    parser.add_argument("--github-output", default=os.environ.get("GITHUB_OUTPUT", ""))
    parser.add_argument("--max-shards", type=int, default=MAX_JOURNEY_SHARDS)
    args = parser.parse_args(argv)

    files = args.files
    if args.event == "pull_request" and files is None:
        files = _changed_files(args.base, args.head)

    result = plan(
        event=args.event,
        scope=args.scope,
        base=args.base,
        files=files,
        max_shards=args.max_shards,
    )

    if args.github_output:
        with open(args.github_output, "a", encoding="utf-8") as handle:
            handle.write(_format_github_output(result))

    print(json.dumps(result, indent=2, sort_keys=True))
    return 0


if __name__ == "__main__":
    sys.exit(main())
