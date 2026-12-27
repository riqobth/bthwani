"""Verify assisted shopping creation and quote consent in an isolated runtime."""
import json
import os
from pathlib import Path
import subprocess
import sys
import uuid

ROOT=Path(__file__).resolve().parents[3]
sys.path.insert(0,str(ROOT/"tests/journeys/_shared"))
from harness import RuntimeHarness,redact_diagnostic  # noqa: E402


def verify(h,operator,customer,other):
    op,buyer,foreign=[str(uuid.UUID(a.subject)) for a in (operator,customer,other)]
    h.sql("INSERT INTO identity.people(id) VALUES (19832801),(19832802),(19832803);"
          "INSERT INTO identity.identity_links(provider_subject,person_id) VALUES "
          f"('{op}',19832801),('{buyer}',19832802),('{foreign}',19832803);"
          "INSERT INTO operators.operators(id,person_id,state) VALUES(19832801,19832801,'active');"
          "INSERT INTO shopping.grants(person_id,capability) VALUES(19832801,'sourcing_manage'),(19832801,'hub_receive');"
          "INSERT INTO geography.cities(id,country_code,name,created_by) VALUES(19832811,'YE','Synthetic city',19832801);"
          "INSERT INTO geography.service_areas(id,city_id,name,created_by) VALUES(19832811,19832811,'Synthetic area',19832801);"
          "INSERT INTO geography.customer_addresses(id,person_id,label,service_area_id,address,recipient_name,is_default) "
          "VALUES(19832812,19832802,'Synthetic home',19832811,'Synthetic street','Synthetic recipient',true),"
          "(19832813,19832803,'Foreign home',19832811,'Foreign street','Foreign recipient',true);")
    def call(path,actor=None,method="GET",body=None):
        return h.call(path,method,body,actor.headers if actor else {})
    status,categories=call("/discovery-categories")
    h.check("Public discovery exposes all three independent services",status==200 and
            {"parcels","rides","shopping"}<={c["destination"] for c in categories if c["active"]})
    category_body={"requestId":str(uuid.uuid4()),"nameAr":"تسوق اختبار الظهور",
                   "destination":"shopping","icon":"shopping-bag","sortOrder":9999,"active":True}
    h.check("Customer cannot manage discovery categories",
            call("/operator/discovery-categories",customer,"POST",category_body)[0]==403)
    status,category=call("/operator/discovery-categories",operator,"POST",category_body)
    h.check("Operator creates an assisted shopping destination",status==200 and category["destination"]=="shopping")
    h.check("Discovery category creation replays",
            call("/operator/discovery-categories",operator,"POST",category_body)==(200,category))
    update={k:category[k] for k in ("nameAr","destination","icon","sortOrder","active","revision")}
    update["active"]=False
    status,hidden=call(f"/operator/discovery-categories/{category['id']}",operator,"PUT",update)
    h.check("Hidden assisted shopping categories leave public discovery",status==200 and not hidden["active"] and
            all(c["id"]!=category["id"] for c in call("/discovery-categories")[1]))
    status,sites=call("/shopping/sites")
    h.check("Sites start without unapproved publications",status==200 and sites==[])
    h.check("Ordinary operators cannot manage site policy",call("/operator/shopping/sites",operator)[0]==403)
    h.check("Customers cannot manage shopping sites",call("/operator/shopping/sites",customer)[0]==403)
    h.sql("INSERT INTO shopping.site_publishers(person_id) VALUES (19832801);")
    for name,domain in [("موقع الاختبار الأول","shopping.example"),("موقع الاختبار الثاني","second-shopping.example"),("موقع الاختبار الثالث","third-shopping.example")]:
        status,created_site=call("/operator/shopping/sites",operator,"POST",{
            "requestId":str(uuid.uuid4()),"name":name,"domain":domain,"active":True})
        h.check("Authorized publisher activates "+domain,status==200 and created_site["domain"]==domain)
    status,sites=call("/shopping/sites")
    h.check("Public shopping sites come from the registry",status==200 and len(sites)==3 and all(x["active"] for x in sites))
    site_body={"requestId":str(uuid.uuid4()),"name":"Synthetic site","domain":"synthetic.example","active":True}
    status,site=call("/operator/shopping/sites",operator,"POST",site_body)
    h.check("Operator creates a shopping site",status==200 and site["domain"]=="synthetic.example")
    h.check("Site creation replays",call("/operator/shopping/sites",operator,"POST",site_body)==(200,site))
    site_update={"name":"Synthetic site updated","domain":"synthetic.example","active":True,"revision":site["revision"]}
    status,site_updated=call(f"/operator/shopping/sites/{site['id']}",operator,"PUT",site_update)
    h.check("Operator updates a shopping site",status==200 and site_updated["name"]=="Synthetic site updated")
    selected_site=next(site for site in sites if site["domain"]=="shopping.example")
    payload={"requestId":str(uuid.uuid4()),"productUrl":"https://shopping.example/item/fixture","siteId":selected_site["id"],
             "optionsText":"blue","quantity":2,
             "destination":{"kind":"saved","addressId":19832812,"addressRevision":"1"}}
    selected={**payload,"requestId":str(uuid.uuid4()),"siteId":site["id"],"productUrl":"https://synthetic.example/item/fixture"}
    h.check("Selected site rejects another domain",call("/shopping/requests",customer,"POST",{**selected,"productUrl":"https://other.example/item"})[0]==400)
    status,selected_result=call("/shopping/requests",customer,"POST",selected)
    h.check("Selected site is captured on the request",status==201 and call("/shopping/requests/by-key/"+selected["requestId"],customer)[1]["siteName"]=="Synthetic site updated")
    without_site={k:v for k,v in payload.items() if k!="siteId"}
    h.check("Creation without an approved site is rejected",call("/shopping/requests",customer,"POST",without_site)[0]==400)
    status,disabled=call(f"/operator/shopping/sites/{site['id']}",operator,"PUT",
                         {**site_update,"active":False,"revision":site_updated["revision"]})
    h.check("Disabled sites leave customer discovery",status==200 and disabled["active"] is False and
            all(s["id"]!=site["id"] for s in call("/shopping/sites")[1]))
    h.check("Disabled site rejects new requests",call("/shopping/requests",customer,"POST",
            {**selected,"requestId":str(uuid.uuid4())})[0]==400)
    h.check("Existing request replays after site is disabled",
            call("/shopping/requests",customer,"POST",selected)==(201,selected_result))
    unauth=call("/shopping/requests",method="POST",body=payload)[0]
    h.check(f"Shopping creation requires authentication (HTTP {unauth})",unauth==401)
    status,created=call("/shopping/requests",customer,"POST",payload)
    h.check("Customer creates a shopping request",status==201 and created["state"]=="draft")
    rid=created["id"]
    h.check("Identical creation replays",call("/shopping/requests",customer,"POST",payload)==(201,created))
    h.check("Changed creation conflicts",call("/shopping/requests",customer,"POST",{**payload,"quantity":3})[0]==409)
    h.check("Foreign saved address cannot be used",call("/shopping/requests",customer,"POST",{
        **payload,"requestId":str(uuid.uuid4()),"destination":{"kind":"saved","addressId":19832813,"addressRevision":"1"}})[0]==409)
    h.check("Foreign key lookup is private",call("/shopping/requests/by-key/"+payload["requestId"],other)[0]==404)
    h.check("Owner key lookup recovers",call("/shopping/requests/by-key/"+payload["requestId"],customer)[1]["id"]==rid)
    h.check("Unscoped customer cannot review operator queue",call("/operator/shopping/requests",customer)[0]==403)
    status,queue=call("/operator/shopping/requests",operator)
    h.check("Scoped operator sees request",status==200 and queue["items"][0]["id"]==rid)
    h.check("Operator sees only destination area",set(queue["items"][0]["destination"])=={
        "serviceAreaId","serviceAreaName","cityId","cityName"})
    h.sql("UPDATE geography.customer_addresses SET address='Changed street',revision=revision+1 WHERE id=19832812;")
    status,snapshot=call("/shopping/requests/by-key/"+payload["requestId"],customer)
    h.check("Captured address remains unchanged after address-book edit",status==200 and snapshot["destination"]["address"]=="Synthetic street")
    h.check("Creation replays after address-book edit",call("/shopping/requests",customer,"POST",payload)==(201,created))
    h.check("Stale saved address cannot create a new request",call("/shopping/requests",customer,"POST",{
        **payload,"requestId":str(uuid.uuid4())})[0]==409)
    quote={"revision":1,"currency":"USD","productMinor":5000,"internationalShipMinor":200,
           "dutiesFeesMinor":0,"localDeliveryMinor":100,"expiresAt":"2090-01-01T00:00:00Z","estimatedDeliveryAt":"2090-01-05T00:00:00Z"}
    status,issued=call(f"/operator/shopping/requests/{rid}/quote",operator,"POST",{"revision":1,"quote":quote})
    h.check("Operator issues itemized quote",status==200 and issued["revision"]==2)
    status,read=call("/shopping/requests/by-key/"+payload["requestId"],customer)
    h.check("Customer reads exact quote",status==200 and read["quote"]["productMinor"]==5000 and read["quote"]["revision"]==1)
    h.check("Foreign customer cannot accept",call(f"/shopping/requests/{rid}/accept-quote",other,"POST",
            {"revision":2,"quoteRevision":1})[0]==409)
    status,accepted=call(f"/shopping/requests/{rid}/accept-quote",customer,"POST",{"revision":2,"quoteRevision":1})
    h.check("Customer accepts current quote",status==200 and accepted["state"]=="accepted" and accepted["revision"]==3)
    h.check("Stale acceptance conflicts",call(f"/shopping/requests/{rid}/accept-quote",customer,"POST",
            {"revision":2,"quoteRevision":1})[0]==409)
    h.check("Creation replay returns current state",call("/shopping/requests",customer,"POST",payload)==(201,accepted))
    purchase=f"/operator/shopping/requests/{rid}"
    command=str(uuid.uuid4())
    intent={"revision":3,"commandId":command}
    h.check("Purchase read requires sourcing authority",call(purchase+"/purchase",customer)[0]==403)
    h.check("No purchase exists before intent",call(purchase+"/purchase",operator)[0]==404)
    status,started=call(purchase+"/purchase-intent",operator,"POST",intent)
    h.check("Purchase intent is durable",status==200 and started["state"]=="purchasing" and started["revision"]==4)
    h.check("Purchase intent replays",call(purchase+"/purchase-intent",operator,"POST",intent)==(200,started))
    unknown={"revision":4,"commandId":command,"outcome":"unknown","diagnosticCode":"timeout"}
    status,marked=call(purchase+"/purchase-outcome",operator,"POST",unknown)
    h.check("Unknown outcome is recorded",status==200 and marked["state"]=="purchase_unknown" and marked["revision"]==5)
    h.check("Unknown purchase cannot start again",call(purchase+"/purchase-intent",operator,"POST",
            {"revision":5,"commandId":str(uuid.uuid4())})[0]==409)
    h.check("Unknown outcome replays",call(purchase+"/purchase-outcome",operator,"POST",unknown)==(200,marked))
    confirmed={"revision":5,"commandId":command,"outcome":"confirmed","externalRef":"SYNTH-API-1"}
    status,done=call(purchase+"/purchase-outcome",operator,"POST",confirmed)
    h.check("Verified purchase reconciles",status==200 and done["state"]=="purchased" and done["revision"]==6)
    status,record=call(purchase+"/purchase",operator)
    h.check("Private purchase evidence reads back",status==200 and record["commandId"]==command and record["externalRef"]=="SYNTH-API-1")
    status,public=call("/shopping/requests/by-key/"+payload["requestId"],customer)
    h.check("Customer projection excludes private purchase evidence",status==200 and "SYNTH-API-1" not in json.dumps(public))
    h.check("Hub queue requires its own grant",call("/operator/shopping/hub-requests",customer)[0]==403)
    status,hub=call("/operator/shopping/hub-requests",operator)
    h.check("Hub sees the purchase reference without the private address",status==200 and
            hub["items"][0]["purchaseRef"]=="SYNTH-API-1" and "Synthetic street" not in json.dumps(hub))
    receipt_body={"revision":6,"conditionNote":"sealed"}
    h.check("Customer cannot receive a shipment",call(purchase+"/hub-receipt",customer,"POST",receipt_body)[0]==403)
    status,received=call(purchase+"/hub-receipt",operator,"POST",receipt_body)
    h.check("Hub receipt records physical intake",status==200 and received["state"]=="received_hub" and received["revision"]==7)
    h.check("Receipt replays without a second intake",call(purchase+"/hub-receipt",operator,"POST",receipt_body)==(200,received))
    h.check("Conflicting receipt is rejected",call(purchase+"/hub-receipt",operator,"POST",
            {**receipt_body,"conditionNote":"damaged"})[0]==409)
    status,hub=call("/operator/shopping/hub-requests",operator)
    h.check("Receipt readback retains condition and source revision",status==200 and
            hub["items"][0]["receipt"]["conditionNote"]=="sealed" and hub["items"][0]["receipt"]["fromRevision"]==6)
    status,public=call("/shopping/requests/by-key/"+payload["requestId"],customer)
    h.check("Customer sees intake without private evidence",status==200 and public["state"]=="received_hub"
            and "SYNTH-API-1" not in json.dumps(public) and "sealed" not in json.dumps(public))
    if os.environ.get("BTHWANI_POSTMAN"):
        sys.path.insert(0,str(ROOT/"tests/journeys/merchant-store-access/qualification"))
        from postman_evidence import run_collection
        key=str(uuid.uuid4())
        body={**payload,"requestId":key,"destination":{"kind":"saved","addressId":19832812,"addressRevision":"2"}}
        status,seed=call("/shopping/requests",customer,"POST",body)
        h.check("Postman shopping seed created",status==201 and seed["state"]=="draft")
        quote_body={"revision":1,"quote":quote}
        fixture={"baseUrl":h.url,"tokenCustomer":customer.token,"tokenOperator":operator.token,
                 "tokenOther":other.token,"requestId":seed["id"],"key":key,
                 "createBody":json.dumps(body),"changedBody":json.dumps({**body,"quantity":3}),
                 "quoteBody":json.dumps(quote_body),"acceptBody":json.dumps({"revision":2,"quoteRevision":1})}
        pm_command=str(uuid.uuid4())
        fixture.update(intentBody=json.dumps({"revision":3,"commandId":pm_command}),
            unknownBody=json.dumps({"revision":4,"commandId":pm_command,"outcome":"unknown","diagnosticCode":"timeout"}),
            retryBody=json.dumps({"revision":5,"commandId":str(uuid.uuid4())}),
            confirmedBody=json.dumps({"revision":5,"commandId":pm_command,"outcome":"confirmed","externalRef":"SYNTH-POSTMAN-1"}),
            hubBody=json.dumps({"revision":6,"conditionNote":"sealed"}),
            hubConflictBody=json.dumps({"revision":6,"conditionNote":"damaged"}))
        run_collection(Path(os.environ["BTHWANI_POSTMAN"]).resolve(),
                       ROOT/"tests/journeys/contract/assisted-shopping",
                       ROOT/"backend/contracts/http/openapi.json",fixture,h.check)
        h.check("Postman shopping replay retained one reconciled and received request",h.sql(
            f"SELECT count(*) FROM shopping.requests r JOIN shopping.hub_receipts h ON h.request_id=r.id "
            f"WHERE r.creation_key='{key}' AND r.state='received_hub' AND h.condition_note='sealed'")=="1")
    if os.environ.get("BTHWANI_BROWSER")=="1":
        h.stage="assisted shopping browser"
        h.sql("INSERT INTO shopping.requests(customer_person_id,creation_key,product_url,quantity) VALUES "
              "(19832802,'b0000000-0000-4000-8000-000000000099','https://example.com/legacy-browser',1);")
        legacy=int(h.sql("SELECT id FROM shopping.requests WHERE creation_key='b0000000-0000-4000-8000-000000000099'"))
        result=subprocess.run([os.environ.get("BTHWANI_NODE","node"),str(ROOT/"tests/journeys/assisted-shopping/browser.cjs")],
          input=json.dumps([h.url,[operator.email,operator.password],[customer.email,customer.password],legacy]),
          text=True,capture_output=True,timeout=240,env={**os.environ,"BTHWANI_WORKTREE":str(h.worktree)})
        if result.returncode:raise RuntimeError(redact_diagnostic(result.stderr[-5000:]))
        receipt=json.loads([x for x in result.stdout.splitlines() if x.startswith("{")][-1])
        h.check("Browser journey persisted and reconciled one purchase",h.sql(
            f"SELECT count(*) FROM shopping.requests r JOIN shopping.hub_receipts h ON h.request_id=r.id "
            f"WHERE r.id={int(receipt['id'])} AND r.state='received_hub' AND h.condition_note='sealed browser box'")=="1")
        h.check("Browser site publication recovered without duplication",h.sql(
            "SELECT count(*) FROM shopping.site_revisions WHERE domain='browser-shopping.example' "
            "AND ((revision=1 AND name='Browser synthetic' AND active) OR "
            "(revision=2 AND name='Browser synthetic changed' AND NOT active))")=="2" and h.sql(
            "SELECT count(*) FROM shopping.sites WHERE domain='browser-shopping.example' "
            "AND revision=2 AND NOT active")=="1")
        h.check("Browser saved the one-time destination",h.sql(
            f"SELECT address FROM shopping.delivery_destinations WHERE request_id={int(receipt['manualId'])}")=="Browser street")
        h.check("Browser recovered the historical destination attachment",h.sql(
            f"SELECT count(*) FROM shopping.delivery_destinations WHERE request_id={legacy} AND attached_from_revision=1")=="1")
    print(f"PASS assisted shopping qualification ({h.checks} checks)",flush=True)


if __name__=="__main__":
    with RuntimeHarness(Path(os.environ.get("BTHWANI_WORKTREE",ROOT)).resolve(),tmpfs=True) as harness:
        verify(harness,*(harness.register_identity(i) for i in range(1,4)))
