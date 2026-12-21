"""Run independent RuntimeHarness journey scripts in parallel."""

from __future__ import annotations

import argparse
import concurrent.futures
import os
import pathlib
import subprocess as sp
import sys
import time

ROOT = pathlib.Path(__file__).resolve().parents[3]
DEFAULT_SUITES = (
    "tests/journeys/contract/run_store_contract.py",
    "tests/journeys/contract/run_auth_browser_contract.py",
    "tests/journeys/contract/run_store_lifecycle_contract.py",
    "tests/journeys/contract/run_catalogue_orders_contract.py",
)


def _run_one(rel: str, env: dict[str, str]) -> tuple[str, int, float, str]:
    start = time.monotonic()
    res = sp.run([sys.executable, "-B", str(ROOT / rel)], env=env, text=True, capture_output=True)
    return rel, res.returncode, time.monotonic() - start, (res.stdout + res.stderr).strip()


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--workers", type=int, default=4)
    parser.add_argument("suites", nargs="*", default=list(DEFAULT_SUITES))
    args = parser.parse_args(argv)
    if args.workers < 1:
        parser.error("--workers must be positive")
    env = dict(os.environ)
    env.setdefault("BTHWANI_WORKTREE", str(ROOT))
    wall_start = time.monotonic()
    failed = 0
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.workers) as pool:
        for rel, code, elapsed, output in pool.map(lambda s: _run_one(s, env), args.suites):
            status = "PASS" if code == 0 else "FAIL"
            print(f"{status} {rel} ({elapsed:.1f}s)", flush=True)
            if code != 0:
                failed += 1
                print(output[-2000:], flush=True)
    total = time.monotonic() - wall_start
    print(f"PARALLEL TOTAL: {len(args.suites) - failed}/{len(args.suites)} passed in {total:.1f}s", flush=True)
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
