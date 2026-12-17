"""Verify the pinned local Postman CLI's complete named assertion evidence.

No authenticated reports, cloud ingestion, or persistent fixture credentials.
The contract collection owns its request cases and assertion names.
"""
from collections import Counter
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
from urllib.parse import parse_qsl, urlsplit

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

HTTP_METHODS = {"get", "post", "put", "patch", "delete", "head", "options", "trace"}
METHOD = re.compile(r"^method: ([A-Z]+)$", re.MULTILINE)
URL = re.compile(r'^url: "\{\{baseUrl\}\}(/[^"\n]+)"$', re.MULTILINE)
STATUS = re.compile(r'pm\.test\("contract status",\s*\(\) => pm\.response\.to\.have\.status\((\d{3})\)\);')


def contract_operations(spec):
    operations = {}
    for path, item in json.loads(spec.read_text(encoding="utf-8"))["paths"].items():
        for method, operation in item.items():
            if method not in HTTP_METHODS:
                continue
            operation_id = operation["operationId"]
            if not operation_id or operation_id in operations:
                raise ValueError("Missing or duplicate OpenAPI operationId")
            query = {parameter["name"]: parameter.get("required", False)
                     for parameter in item.get("parameters", []) + operation.get("parameters", [])
                     if parameter.get("in") == "query"}
            operations[operation_id] = (method.upper(), path, operation["responses"], query)
    return operations


def case_operations(collection, operations):
    """Resolve each saved method/path/status against the original OpenAPI, not a second spec."""
    result = {}
    for request in sorted(collection.glob("*.request.yaml")):
        source = request.read_text(encoding="utf-8")
        fields = [pattern.findall(source) for pattern in (METHOD, URL, STATUS)]
        if any(len(matches) != 1 for matches in fields):
            raise ValueError("Saved request must declare one contract method, URL and status")
        method, url, status = (values[0] for values in fields)
        if "#" in url:
            raise ValueError("Saved contract URL cannot include a fragment")
        raw_path, separator, raw_query = url.partition("?")
        actual = raw_path.split("/")
        query_names = [name for name, _ in parse_qsl(raw_query, strict_parsing=True, keep_blank_values=True)]
        if separator and not query_names or len(query_names) != len(set(query_names)):
            raise ValueError("Saved query parameters must be named once")
        matches = []
        for op_id, (verb, path, responses, query) in operations.items():
            template = path.split("/")
            if verb != method or len(template) != len(actual):
                continue
            if all(t == a or (t.startswith("{") and t.endswith("}") and a) for t, a in zip(template, actual)):
                matches.append((sum(not t.startswith("{") for t in template), op_id, responses, query))
        matches.sort(key=lambda entry: entry[0], reverse=True)
        if not matches or (len(matches) > 1 and matches[0][0] == matches[1][0]):
            raise ValueError("Saved request has no unambiguous OpenAPI operation")
        _, op_id, responses, query = matches[0]
        required = {name for name, flag in query.items() if flag}
        if not required.issubset(query_names) or not set(query_names).issubset(query):
            raise ValueError("Saved query parameters do not match the owning OpenAPI operation")
        if status not in responses:
            raise ValueError("Saved status is not declared in the owning OpenAPI operation")
        result[request.name.removesuffix(".request.yaml")] = {"operationId": op_id, "status": int(status)}
    if result.keys() != expected_cases(collection).keys():
        raise ValueError("Coverage and named request inventory differ")
    return result


def collection_digest(collection):
    digest = hashlib.sha256()
    for path in sorted(collection.rglob("*")):
        if path.is_file():
            digest.update(str(path.relative_to(collection)).encode())
            digest.update(b"\0")
            digest.update(hashlib.sha256(path.read_bytes()).digest())
    return digest.hexdigest()


def run_collection(postman, collection, spec, fixture, check):
    """Run saved requests only against the caller's disposable loopback target."""
    endpoint = urlsplit(fixture["baseUrl"])
    if endpoint.scheme != "http" or endpoint.hostname != "127.0.0.1" or not endpoint.port or endpoint.path or endpoint.query or endpoint.fragment or endpoint.username:
        raise ValueError("Postman requires an isolated loopback fixture")
    operations = contract_operations(spec)
    cases = expected_cases(collection)
    coverage = case_operations(collection, operations)
    with tempfile.TemporaryDirectory(prefix="postman-fixture-") as directory:
        home = Path(directory)
        # Keep this run outside the bound repository and its cloud auth context.
        saved = home / "collection"
        shutil.copytree(collection, saved)
        if collection_digest(saved) != collection_digest(collection):
            raise ValueError("Postman collection copy changed")
        data = home / "rows.json"
        data.write_text(json.dumps([fixture]))
        data.chmod(0o600)
        env = {k: os.environ[k] for k in ("PATH", "LANG", "LC_ALL", "CI") if k in os.environ}
        env.update(HOME=str(home), XDG_CONFIG_HOME=str(home / "config"),
                   XDG_CACHE_HOME=str(home / "cache"), XDG_DATA_HOME=str(home / "data"))
        def invoke(*args, timeout):
            return subprocess.run([str(postman), *args], env=env, cwd=home,
                                  capture_output=True, text=True, timeout=timeout)
        version = invoke("--version", timeout=15)
        check("qualified Postman CLI version", version.returncode == 0 and version.stdout.strip() == "1.83.0")
        lint = invoke("collection", "lint", str(saved), timeout=30)
        check("Postman collection lint clean", lint.returncode == 0 and "Errors: 0 | Warnings: 0" in lint.stdout)
        run = invoke("collection", "run", str(saved), "--iteration-data", str(data),
                     "--no-report-events", timeout=120)
        check("Postman contract run succeeds", run.returncode == 0)
        count, assertions = verify_evidence(run.stdout, cases)
        check("Postman all saved named request cases and assertions passed", True)
    covered = sorted({entry["operationId"] for entry in coverage.values()})
    report = {"collection": collection.name, "contractSha256": hashlib.sha256(spec.read_bytes()).hexdigest(),
              "collectionSha256": collection_digest(collection), "cliVersion": "1.83.0",
              "requests": count, "assertions": assertions, "failures": 0,
              "operationCount": len(operations), "coveredOperations": covered,
              "cases": {name: {**coverage[name], "passedAssertions": sorted(cases[name])} for name in sorted(cases)}}
    for key, variable in (("testedCommit", "GITHUB_SHA"), ("pullRequestHead", "BTHWANI_POSTMAN_PR_HEAD")):
        value = os.environ.get(variable, "")
        if value and re.fullmatch(r"[0-9a-f]{40}", value):
            report[key] = value
    if os.environ.get("BTHWANI_POSTMAN_EVIDENCE_DIR"):
        output = Path(os.environ["BTHWANI_POSTMAN_EVIDENCE_DIR"])
        output.mkdir(parents=True, exist_ok=True)
        (output / (collection.name + ".json")).write_text(json.dumps(report, indent=2) + "\n")
    print(f"Postman summary: {collection.name}: {count} request cases, {assertions} assertions, 0 failures; {len(covered)}/{len(operations)} operations", flush=True)
    return report
