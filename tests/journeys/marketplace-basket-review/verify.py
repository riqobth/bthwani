"""Run the review against a named disposable synthetic live profile."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess as sp
import sys
import urllib.request

parser=argparse.ArgumentParser()
parser.add_argument("--profile",required=True)
args=parser.parse_args()
if not re.fullmatch(r"[a-z][a-z0-9-]{0,23}",args.profile) or args.profile=="default":
    parser.error("A named isolated synthetic profile is required")
name=hashlib.sha256(bytes(Path.cwd())).hexdigest()[:12]+"-"+args.profile
container="bthwani-live-"+name+"-db-1"
labels=json.loads(sp.check_output(["docker","inspect","--format","{{json .Config.Labels}}",container]))
if labels.get("com.docker.compose.project")!="bthwani-live-"+name or labels.get("com.docker.compose.service")!="db":
    raise SystemExit("Unexpected local database container")
command=["docker","exec","-i",container,"psql","-XqAt","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"]
def sql(query):
    return sp.check_output(command,input=query,text=True)
sql((Path(__file__).parent/"seed.sql").read_text())
data=json.loads(sql("""SELECT json_build_object('store',d.id,'target',
 (SELECT id FROM merchants.stores WHERE name='متجر مقارنة السلة الثاني'),
 'items',(SELECT json_agg(json_build_object('id',id,'title',title) ORDER BY id)
 FROM catalog.owner_items WHERE store_id=d.id))
 FROM merchants.stores d WHERE d.name='متجر مقارنة السلة الأول'"""))
data["items"]=list({x["title"].split(" · ")[0]:x for x in data["items"]}.values())
if os.environ.get("BTHWANI_POSTMAN"):
    root=Path.cwd()
    sys.path.insert(0,str(root/"tests/journeys/merchant-store-access/qualification"))
    from postman_evidence import run_collection
    def check(name,condition):
        if not condition: raise AssertionError(name)
        print("PASS",name,flush=True)
    first,second,third=[x["id"] for x in data["items"]]
    run_collection(Path(os.environ["BTHWANI_POSTMAN"]).resolve(),
        root/"tests/journeys/contract/marketplace-basket-review",root/"backend/contracts/http/openapi.json",
        {"baseUrl":"http://127.0.0.1:60282","storeId":data["store"],"targetId":data["target"],"firstId":first,
         "body":json.dumps({"items":[{"itemId":i,"quantity":2} for i in (first,second,third)]})},check)
env={**os.environ,"BTHWANI_BROWSER_CHANNEL":os.environ.get("BTHWANI_BROWSER_CHANNEL","chrome")}
result=sp.run(["node",str(Path(__file__).parent/"browser.cjs")],input=json.dumps(data),text=True,env=env)
raise SystemExit(result.returncode)
