"""Verify the pinned local Postman CLI's complete named assertion evidence.

No authenticated reports, cloud ingestion, or persistent fixture credentials.
The contract collection owns its request cases and assertion names.
"""
from collections import Counter
import re

ANSI = re.compile(r"\x1b\[[0-?]*[ -/]*[@-~]")
ASSERTION = re.compile(r'^\s*pm\.test\("([^"]+)",', re.MULTILINE)
TOTAL = re.compile(r"^\|\s*(iterations|requests|test-scripts|assertions)\s*\|\s*(\d+)\s*\|\s*(\d+)\s*\|$", re.MULTILINE)


def expected_cases(collection):
    cases = {}
    for path in sorted(collection.glob("*.request.yaml")):
        name = path.name.removesuffix(".request.yaml")
        assertions = ASSERTION.findall(path.read_text(encoding="utf-8"))
        if not assertions or len(set(assertions)) != len(assertions):
            raise ValueError("Each saved request must have unique named assertions")
        cases[name] = Counter(assertions)
    if not cases:
        raise ValueError("No saved contract requests")
    return cases


def verify_evidence(stdout, cases):
    """Reject missing, duplicated, extra or failing cases/assertions and totals."""
    output = ANSI.sub("", stdout)
    observed = {}
    current = None
    for line in output.splitlines():
        if line.startswith("Root "):
            current = line.removeprefix("Root ").strip()
            if current not in cases or current in observed:
                raise ValueError("Unexpected or repeated Postman request")
            observed[current] = Counter()
        elif line.lstrip().startswith("Pass  "):
            if current is None:
                raise ValueError("Assertion without saved request")
            observed[current][line.strip().removeprefix("Pass").strip()] += 1
    if observed != cases:
        raise ValueError("Postman named request/assertion evidence differs from collection")
    count = sum(sum(v.values()) for v in cases.values())
    expected = {"iterations": (1, 0), "requests": (len(cases), 0),
                "test-scripts": (len(cases), 0), "assertions": (count, 0)}
    rows = TOTAL.findall(output)
    if len(rows) != len(expected) or {k: (int(n), int(f)) for k, n, f in rows} != expected:
        raise ValueError("Postman execution totals missing, inconsistent or failed")
    return len(cases), count
