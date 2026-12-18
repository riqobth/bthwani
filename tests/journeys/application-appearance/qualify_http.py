"""Exercise a synthetic local profile. Configuration and credentials arrive on stdin."""
import atexit
import json
import sys
import urllib.error
import urllib.request

config=json.load(sys.stdin)
api=config["api"]
identity=config["identity"]

def call(origin,path,method="GET",body=None,token=None):
    headers={"Content-Type":"application/json"}
    if token: headers["X-Session-Token"]=token
    req=urllib.request.Request(origin+path,method=method,headers=headers,
                               data=json.dumps(body).encode() if body is not None else None)
    try:
        with urllib.request.urlopen(req,timeout=15) as response:
            raw=response.read()
            return response.status,json.loads(raw) if raw else None
    except urllib.error.HTTPError as error:
        return error.code,None

def expect(result,status=200):
    actual,value=result
    if actual!=status: raise AssertionError(f"HTTP {actual}, expected {status}")
    return value

def login(credentials):
    email,password=credentials
    flow=expect(call(identity,"/self-service/login/api"))
    session=expect(call(identity,"/self-service/login?flow="+flow["id"],"POST",
                        {"method":"password","identifier":email,"password":password}))
    token=session["session_token"]
    atexit.register(lambda:call(identity,"/self-service/logout/api","DELETE",{"session_token":token}))
    return token

operator=login(config["operator"])
merchant=login(config["merchant"])
path="/operator/appearance/apps/captain"
original=expect(call(api,path,token=operator))
expect(call(api,path,token=merchant),403)
expect(call(api,"/merchant/appearance",token=operator),403)
expect(call(api,path,"POST",{"revision":original["revision"],"command":"save",
                             "value":{"accent":"#FFFFFF","personalAllowed":False}},operator),400)
store_path="/operator/appearance/store-default"
store_state=expect(call(api,store_path,token=operator))
expect(call(api,store_path,token=merchant),403)
store_saved=expect(call(api,store_path,"POST",{"revision":store_state["revision"],"command":"save",
                        "value":{"template":"featured","accent":"#2455E6"}},operator))
try:
    expect(call(api,store_path,"POST",{"revision":store_state["revision"],"command":"publish"},operator),409)
finally:
    expect(call(api,store_path,"POST",{"revision":store_saved["revision"],"command":"save",
                                     "value":store_state["draft"]},operator))
current=None
personal=None
personal_changed=False
try:
    current=expect(call(api,path,"POST",{"revision":original["revision"],"command":"save",
                                        "value":{"accent":"#2455E6","personalAllowed":False}},operator))
    expect(call(api,path,"POST",{"revision":original["revision"],"command":"publish"},operator),409)
    current=expect(call(api,path,"POST",{"revision":current["revision"],"command":"publish"},operator))
    assert expect(call(api,"/appearance/apps/captain"))["accent"]=="#2455E6"
    personal=expect(call(api,"/merchant/appearance",token=merchant))
    if personal["allowed"]:
        updated=expect(call(api,"/merchant/appearance","POST",
                            {"revision":personal["revision"],"accent":"#176344"},merchant))
        personal_changed=True
        assert updated["accent"]=="#176344"
        expect(call(api,"/merchant/appearance","POST",
                    {"revision":personal["revision"],"accent":None},merchant),409)
        reset=expect(call(api,"/merchant/appearance","POST",
                          {"revision":updated["revision"],"accent":None},merchant))
        assert reset["accent"] is None
    print("PASS authenticated appearance scope, validation, conflict and publication")
finally:
    if personal_changed:
        latest=expect(call(api,"/merchant/appearance",token=merchant))
        expect(call(api,"/merchant/appearance","POST",
                    {"revision":latest["revision"],"accent":personal["accent"]},merchant))
    if current:
        latest=expect(call(api,path,token=operator))
        latest=expect(call(api,path,"POST",{"revision":latest["revision"],"command":"save",
                                           "value":original["published"]},operator))
        latest=expect(call(api,path,"POST",{"revision":latest["revision"],"command":"publish"},operator))
        if original["draft"]!=original["published"]:
            expect(call(api,path,"POST",{"revision":latest["revision"],"command":"save",
                                         "value":original["draft"]},operator))
