"""Validate the aggregate Product check against the selected job results."""
import json
import os
import sys

from scope import SCOPES

JOB_SCOPES = {
    "tooling": ("tooling",),
    "backend": ("backend",),
    "database": ("database",),
    "frontend": ("frontend", "typecheck"),
    "contracts": ("contracts",),
}


def gate_errors(needs):
    errors = []
    scope = needs.get("scope", {})
    if scope.get("result") != "success":
        errors.append("scope did not succeed")
    outputs = scope.get("outputs", {})
    for name in SCOPES:
        if outputs.get(name) not in ("true", "false"):
            errors.append(f"missing or invalid scope output: {name}")
    for job, scopes in JOB_SCOPES.items():
        selected = any(outputs.get(name) == "true" for name in scopes)
        expected = "success" if selected else "skipped"
        actual = needs.get(job, {}).get("result", "missing")
        if actual != expected:
            errors.append(f"{job}: expected {expected}, got {actual}")
    return errors


def main():
    try:
        needs = json.loads(os.environ["NEEDS_JSON"])
        if not isinstance(needs, dict):
            raise ValueError("invalid needs")
        errors = gate_errors(needs)
    except (KeyError, TypeError, ValueError):
        print("Invalid CI job evidence", file=sys.stderr)
        return 1
    if errors:
        for error in errors:
            print(error, file=sys.stderr)
        return 1
    print("Product gate passed for the selected checks.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
