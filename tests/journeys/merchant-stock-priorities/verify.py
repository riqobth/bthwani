"""Run against a named isolated synthetic live profile."""
import argparse, hashlib, json, os, re, subprocess as sp, sys, urllib.request
from pathlib import Path

parser=argparse.ArgumentParser()
parser.add_argument("--profile",required=True)
args=parser.parse_args()
if not re.fullmatch(r"[a-z][a-z0-9-]{0,23}",args.profile) or args.profile=="default":
    parser.error("A named isolated synthetic profile is required")
name=hashlib.sha256(bytes(Path.cwd())).hexdigest()[:12]+"-"+args.profile
state=Path.home()/".local/state/bthwani"/name
project="bthwani-live-"+name
container=project+"-db-1"
labels=json.loads(sp.check_output(["docker","inspect","--format","{{json .Config.Labels}}",container]))
if labels.get("com.docker.compose.project")!=project or labels.get("com.docker.compose.service")!="db":
    raise SystemExit("Unexpected local database container")
command=["docker","exec","-i",container,"psql","-XqAt","-v","ON_ERROR_STOP=1","-U","postgres","-d","stores"]
here=Path(__file__).parent
sp.run(command,input=(here/"seed.sql").read_text(),text=True,check=True,capture_output=True)
query="""SELECT json_build_object('store',s.id,'foreign',(SELECT id FROM merchants.stores WHERE name='متجر خارج الصلاحية'),
 'items',(SELECT json_agg(id ORDER BY id) FROM catalog.store_items WHERE store_id=s.id))
 FROM merchants.stores s WHERE s.name='متجر أولويات المخزون'"""
data=json.loads(sp.check_output(command,input=query,text=True))
data["credentials"]=(state/"merchant.txt").read_text().splitlines()
if os.environ.get("BTHWANI_POSTMAN"):
    root=Path.cwd()
    sys.path.insert(0,str(root/"tests/journeys/merchant-store-access/qualification"))
    from postman_evidence import run_collection

    # Use only the isolated profile's synthetic identity and loopback API.
    def identity_call(path,body=None):
        request=urllib.request.Request("http://127.0.0.1:60281"+path,
            data=None if body is None else json.dumps(body).encode(),
            headers={"Accept":"application/json","Content-Type":"application/json"})
        with urllib.request.urlopen(request,timeout=10) as response:
            return json.load(response)

    flow=identity_call("/self-service/login/api")
    session=identity_call("/self-service/login?flow="+flow["id"],
        {"method":"password","identifier":data["credentials"][0],"password":data["credentials"][1]})
    def check(name,condition):
        if not condition:
            raise AssertionError(name)
        print("PASS",name,flush=True)
    run_collection(Path(os.environ["BTHWANI_POSTMAN"]).resolve(),
        root/"tests/journeys/contract/merchant-stock-priorities",
        root/"backend/contracts/http/openapi.json",
        {"baseUrl":"http://127.0.0.1:60282","storeId":data["store"],
         "foreignId":data["foreign"],"emptyId":data["items"][1],
         "lowId":data["items"][0],"tokenMerchant":session["session_token"]},check)
env={**os.environ,"BTHWANI_BROWSER_CHANNEL":os.environ.get("BTHWANI_BROWSER_CHANNEL","chrome")}
result=sp.run(["node",str(here/"browser.cjs")],input=json.dumps(data),text=True,env=env)
raise SystemExit(result.returncode)
