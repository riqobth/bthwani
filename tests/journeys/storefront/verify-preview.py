"""Run browser checks against the local synthetic storefront-ui profile."""
import argparse
import importlib
import json
import pathlib
import subprocess
import sys

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
seed = importlib.import_module("seed-preview")

parser = argparse.ArgumentParser()
parser.add_argument("--state", type=pathlib.Path, required=True)
parser.add_argument("--screenshots", type=pathlib.Path)
args = parser.parse_args()
seed.STATE = args.state.resolve()
if not seed.STATE.name.endswith("-storefront-ui") or not seed.STATE.is_dir():
    raise RuntimeError("Use the local storefront-ui synthetic profile")
token = seed.login("merchant")
stores = seed.request(seed.API, "/stores", token=token)
store = next(s for s in stores if s["name"] == "متجر النخيل")
email, password = (seed.STATE / "merchant.txt").read_text().splitlines()
if args.screenshots:
    args.screenshots.mkdir(parents=True, exist_ok=True)
for script, data in (
    ("browser.cjs", ["http://customer.localhost:60279", store["id"],
                     str(args.screenshots.resolve()) if args.screenshots else None]),
    ("merchant-browser.cjs", ["http://merchant.localhost:60279", email, password, token, store["id"]]),
):
    subprocess.run(["node", str(HERE / script)], input=json.dumps(data), text=True, check=True)
