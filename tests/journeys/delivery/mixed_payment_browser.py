"""Run the mixed-payment Web journey against an isolated local live profile."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess as sp

parser = argparse.ArgumentParser()
parser.add_argument("--profile", required=True)
parser.add_argument("--resume-order", type=int)
args = parser.parse_args()
if not re.fullmatch(r"[a-z][a-z0-9-]{0,23}", args.profile) or args.profile == "default":
    parser.error("A named isolated synthetic profile is required")
root = Path.cwd()
name = hashlib.sha256(bytes(root)).hexdigest()[:12] + "-" + args.profile
state = Path.home() / ".local/state/bthwani" / name
project = "bthwani-live-" + name
for role in ("customer", "merchant", "captain", "operator"):
    if not (state / (role + ".txt")).is_file():
        raise SystemExit("Run ./dev live up all --profile <name> --delivery-demo first")
container = project + "-db-1"
labels = json.loads(sp.check_output(["docker", "inspect", "--format", "{{json .Config.Labels}}", container]))
if labels.get("com.docker.compose.project") != project or labels.get("com.docker.compose.service") != "db":
    raise SystemExit("Unexpected local database container")
command = ["docker", "exec", "-i", container, "psql", "-XqAt", "-v", "ON_ERROR_STOP=1", "-U", "postgres", "-d", "stores"]
seed = Path(__file__).with_name("mixed-payment-seed.sql").read_text()
sp.run(command, input=seed, text=True, check=True, capture_output=True)
query = """SELECT json_build_object('store',s.id,'item',i.id) FROM merchants.stores s
JOIN catalog.store_items i ON i.store_id=s.id WHERE s.name='متجر اختبار الدفع المختلط'"""
fixture = json.loads(sp.check_output(command, input=query, text=True))
credentials = {role: (state / (role + ".txt")).read_text().splitlines()
               for role in ("customer", "merchant", "captain", "operator")}
payload = {**fixture, "credentials": credentials, "resumeOrder": args.resume_order}
environment = {**os.environ, "BTHWANI_BROWSER_CHANNEL": os.environ.get("BTHWANI_BROWSER_CHANNEL", "chrome")}
result = sp.run(["node", str(Path(__file__).with_name("mixed-payment-browser.cjs"))],
                input=json.dumps(payload), text=True, env=environment)
raise SystemExit(result.returncode)
