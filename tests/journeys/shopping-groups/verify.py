"""Verify scoped shopping groups, custody and customer proof through the real API and Web apps."""
import json
import os
from pathlib import Path
import subprocess
import sys
import uuid

ROOT=Path(__file__).resolve().parents[3]
sys.path.insert(0,str(ROOT/"tests/journeys/_shared"))
from harness import RuntimeHarness,redact_diagnostic  # noqa: E402


def verify(h,operator,hub,assign,captain,customer,foreign):
    op,hs,gs,cap,buyer,other=[str(uuid.UUID(a.subject)) for a in (operator,hub,assign,captain,customer,foreign)]
    h.stage="shopping group setup"
    h.sql("INSERT INTO identity.people(id) VALUES (19832901),(19832902),(19832903),(19832904),(19832905),(19832906),(19832907);"
          "INSERT INTO identity.identity_links(provider_subject,person_id) VALUES "
          f"('{op}',19832901),('{hs}',19832902),('{gs}',19832903),('{cap}',19832904),('{buyer}',19832905),('{other}',19832906);"
          "INSERT INTO operators.operators(id,person_id,state) VALUES "
          "(19832901,19832901,'active'),(19832902,19832902,'active'),(19832903,19832903,'active');"
          "INSERT INTO fulfillment.captains(person_id,active,available_until) VALUES "
          "(19832904,true,now()+interval '2 hours'),(19832906,true,NULL);"
          "INSERT INTO shopping.grants(person_id,capability) VALUES "
          "(19832901,'sourcing_manage'),(19832901,'hub_receive'),(19832901,'group_assign'),"
          "(19832902,'hub_receive'),(19832903,'group_assign');"
          "INSERT INTO shopping.site_publishers(person_id) VALUES (19832901);"
          "INSERT INTO fulfillment.vehicle_identity_authorities(namespace,label,active) VALUES ('group_runtime','Synthetic',true);"
          "INSERT INTO fulfillment.vehicle_registry_reviewers(person_id,active) VALUES (19832901,true);"
          "INSERT INTO fulfillment.vehicle_policy_publishers(person_id,active) VALUES (19832901,true);"
          "INSERT INTO fulfillment.vehicle_assignment_operators(person_id,active) VALUES (19832901,true);"
          "INSERT INTO merchants.merchants(id,person_id,state) VALUES (19832907,19832907,'active');"
          "INSERT INTO merchants.stores(id,name) VALUES (19832910,'Synthetic experience');"
          "INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES (19832910,19832907);"
          "INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor) "
          "VALUES (19832911,gen_random_uuid(),19832905,19832910,'completed','USD',100);"
          "INSERT INTO fulfillment.deliveries(order_id,captain_id,stage) VALUES (19832911,19832904,'delivered');"
          "INSERT INTO geography.cities(id,country_code,name,created_by) VALUES (19832912,'YE','Group city',19832901);"
          "INSERT INTO geography.service_areas(id,city_id,name,created_by) VALUES (19832912,19832912,'Group area',19832901);")
    h.sql(f"""DO $$ DECLARE v jsonb; vid bigint; svc text; BEGIN
      v:=fulfillment.register_vehicle('{cap}',gen_random_uuid(),'car','GROUP-RUNTIME','Synthetic','white');
      vid:=(v->>'id')::bigint;
      PERFORM fulfillment.review_registered_vehicle('{op}',gen_random_uuid(),vid,(v->>'revision')::bigint,
        'verified','ok','group_runtime','GROUPRUNTIME',NULL);
      PERFORM fulfillment.select_registered_vehicle('{cap}',gen_random_uuid(),vid,0);
      FOREACH svc IN ARRAY ARRAY['store','ride','parcel','shopping'] LOOP
       PERFORM fulfillment.publish_vehicle_service_policy('{op}',gen_random_uuid(),svc,0,
        '{{"vehicleTypes":["car"],"documents":[],"timeZone":"UTC"}}');
      END LOOP;
      PERFORM fulfillment.activate_vehicle_assignment('{op}',gen_random_uuid(),1);
     END $$;""")
    def call(path,actor=None,method="GET",body=None):
        return h.call(path,method,body,actor.headers if actor else None)
    def key(): return str(uuid.uuid4())
    status,site=call("/operator/shopping/sites",operator,"POST",{
      "requestId":key(),"name":"Synthetic shopping site","domain":"shopping.example","active":True})
    h.check("Operator publishes the site for the complete delivery journey",status==200 and site["active"])
    def seed(suffix):
        status,r=call("/shopping/requests",customer,"POST",{"requestId":key(),
         "productUrl":"https://shopping.example/group-"+suffix,"siteId":site["id"],"optionsText":"blue","quantity":1,
         "destination":{"kind":"manual","serviceAreaId":19832912,"address":"Private street","recipientName":"Recipient"}})
        h.check("Customer creates "+suffix,status==201)
        rid=r["id"]
        quote={"revision":1,"currency":"USD","productMinor":100,"internationalShipMinor":0,"dutiesFeesMinor":0,
               "localDeliveryMinor":0,"expiresAt":"2090-01-01T00:00:00Z","estimatedDeliveryAt":"2090-01-05T00:00:00Z"}
        h.check("Quote "+suffix,call(f"/operator/shopping/requests/{rid}/quote",operator,"POST",{"revision":1,"quote":quote})[0]==200)
        h.check("Consent "+suffix,call(f"/shopping/requests/{rid}/accept-quote",customer,"POST",{"revision":2,"quoteRevision":1})[0]==200)
        command=key();base=f"/operator/shopping/requests/{rid}"
        h.check("Purchase intent "+suffix,call(base+"/purchase-intent",operator,"POST",{"commandId":command,"revision":3})[0]==200)
        h.check("Purchase evidence "+suffix,call(base+"/purchase-outcome",operator,"POST",
          {"commandId":command,"revision":4,"outcome":"confirmed","externalRef":"PO-"+suffix})[0]==200)
        status,received=call(base+"/hub-receipt",operator,"POST",{"revision":5,"conditionNote":"sealed"})
        h.check("Hub receipt "+suffix,status==200 and received["state"]=="received_hub")
        return rid,received["revision"]
    h.stage="shopping group API"
    r1,r2=seed("one"),seed("two")
    h.check("Group queue requires assignment grant",call("/operator/shopping/group-ready-requests",hub)[0]==403)
    h.check("Hub queue requires hub grant",call("/operator/shopping/group-hub-items",assign)[0]==403)
    h.check("Hub-only operator can read custody queue",call("/operator/shopping/group-hub-items",hub)==(200,{"items":[],"next":None}))
    status,candidates=call("/operator/shopping/group-candidates",assign)
    h.check("Candidate projection contains verified vehicle and Store experience",
            status==200 and len(candidates["items"])==1 and candidates["items"][0]["completedStoreMissions"]==1)
    c=candidates["items"][0]
    body={"commandId":key(),"captainPersonId":c["captainPersonId"],"vehicleId":c["vehicleId"],
          "selectionRevision":c["selectionRevision"],"identityRevision":c["identityRevision"],
          "requests":[{"id":i,"revision":v} for i,v in sorted([r1,r2])]}
    h.check("Hub-only operator cannot create group",call("/operator/shopping/groups",hub,"POST",body)[0]==403)
    status,created=call("/operator/shopping/groups",assign,"POST",body)
    h.check("Assignment operator creates group",status==200)
    gid=created["id"]
    h.check("Group creation replays",call("/operator/shopping/groups",assign,"POST",body)==(200,created))
    h.check("Changed command conflicts",call("/operator/shopping/groups",assign,"POST",{**body,"requests":body["requests"][:1]})[0]==409)
    h.check("Foreign captain cannot see offer",call("/captain/shopping/groups",foreign)[1]["items"]==[])
    accept={"commandId":key(),"revision":1}
    status,accepted=call(f"/captain/shopping/groups/{gid}/accept",captain,"POST",accept)
    h.check("Selected captain accepts and reserves one vehicle",status==200 and accepted["revision"]==2)
    h.check("Acceptance replays",call(f"/captain/shopping/groups/{gid}/accept",captain,"POST",accept)==(200,accepted))
    status,queue=call("/operator/shopping/group-hub-items",hub)
    h.check("Hub-only operator reads assigned parcels without private destinations",status==200 and
            len(queue["items"])==2 and "Private street" not in json.dumps(queue))
    item=f"/operator/shopping/groups/{gid}/items/{r1[0]}"
    release={"commandId":key(),"groupRevision":2,"itemRevision":2,"conditionNote":"sealed"}
    h.check("Assignment grant cannot release custody",call(item+"/release",assign,"POST",release)[0]==403)
    status,released=call(item+"/release",hub,"POST",release)
    h.check("Hub records release",status==200 and released["revision"]==3)
    h.check("Release replays",call(item+"/release",hub,"POST",release)==(200,released))
    capitem=f"/captain/shopping/groups/{gid}/items/{r1[0]}"
    h.check("Destination is hidden before acknowledgement",call(capitem, captain)[0]==404)
    ack={"commandId":key(),"groupRevision":3,"itemRevision":3}
    status,acknowledged=call(capitem+"/acknowledge",captain,"POST",ack)
    h.check("Captain acknowledges physical receipt",status==200 and acknowledged["revision"]==4)
    status,details=call(capitem,captain)
    h.check("Only assigned captain sees destination and proof",status==200 and details["address"]=="Private street" and call(capitem,foreign)[0]==404)
    status,delivery=call("/shopping/delivery-items",customer)
    h.check("Customer sees own delivery without proof",status==200 and len(delivery["items"])==1 and "proof" not in delivery["items"][0])
    h.check("Foreign customer sees no delivery",call("/shopping/delivery-items",foreign)[1]["items"]==[])
    confirm=f"/shopping/groups/{gid}/items/{r1[0]}/confirm"
    wrong={"commandId":key(),"itemRevision":4,"proof":"00000000" if details["proof"]!="00000000" else "11111111"}
    status,rejected=call(confirm,customer,"POST",wrong)
    h.check("Wrong proof persists cooldown",status==200 and rejected["proofRejected"] is True)
    h.check("Rejected proof replays",call(confirm,customer,"POST",wrong)==(200,rejected))
    h.check("Changed rejected command conflicts",call(confirm,customer,"POST",{**wrong,"proof":details["proof"]})[0]==409)
    h.sql(f"UPDATE fulfillment.shopping_group_proofs SET retry_after=NULL WHERE group_id={gid} AND request_id={r1[0]}")
    good={"commandId":key(),"itemRevision":4,"proof":details["proof"]}
    h.check("Foreign customer cannot confirm",call(confirm,foreign,"POST",good)[0]==404)
    status,done=call(confirm,customer,"POST",good)
    h.check("Customer confirms their item",status==200 and done["revision"]==5)
    h.check("Confirmation replays",call(confirm,customer,"POST",good)==(200,done))
    status,financial=call("/operator/finance/shopping-evidence",operator)
    h.check("Finance reads exact delivered quote without a posting",status==200 and
      len(financial["items"])==1 and financial["items"][0]["requestId"]==r1[0] and
      financial["items"][0]["currency"]=="USD" and financial["items"][0]["productMinor"]==100 and
      financial["items"][0]["settlementState"]=="policy_required")
    h.check("Customer cannot read finance evidence",call("/operator/finance/shopping-evidence",customer)[0]==403)
    status,attention=call("/operator/finance/shopping-evidence?state=policy_required",operator)
    h.check("Finance attention returns only the delivered policy evidence",status==200 and
      attention["items"]==financial["items"] and attention["items"][0]["requestId"]==r1[0])
    h.check("Policy attention rejects invalid filters and foreign roles",
      call("/operator/finance/shopping-evidence?state=returned",operator)[0]==400 and
      call("/operator/finance/shopping-evidence?state=policy_required&state=policy_required",operator)[0]==400 and
      call("/operator/finance/shopping-evidence?state=policy_required",customer)[0]==403)
    evidence_id=attention["items"][0]["evidenceId"]
    h.check("Policy attention preserves the exclusive cursor",
      call(f"/operator/finance/shopping-evidence?state=policy_required&before={evidence_id}",operator)==
      (200,{"items":[],"next":None}))
    h.check("Reservation remains for other item",h.sql(
      f"SELECT count(*) FROM fulfillment.vehicle_assignment_reservations WHERE kind='shopping' AND task_id={gid} AND released_at IS NULL")=="1")
    status,closed=call(f"/operator/shopping/groups/{gid}/items/{r2[0]}/cancel",assign,"POST",
      {"commandId":key(),"groupRevision":5,"itemRevision":2})
    h.check("Unreleased item returns to hub and closes reservation",status==200 and closed["revision"]==6)
    if os.environ.get("BTHWANI_POSTMAN"):
        sys.path.insert(0,str(ROOT/"tests/journeys/merchant-store-access/qualification"))
        from postman_evidence import run_collection
        a,b=seed("postman-a"),seed("postman-b")
        create={"commandId":key(),"captainPersonId":c["captainPersonId"],"vehicleId":c["vehicleId"],
          "selectionRevision":c["selectionRevision"],"identityRevision":c["identityRevision"],
          "requests":[{"id":i,"revision":v} for i,v in sorted([a,b])]}
        fixture={"baseUrl":h.url,"tokenOperator":operator.token,"tokenCaptain":captain.token,
          "tokenCustomer":customer.token,"tokenHub":hub.token,"requestOne":a[0],"requestTwo":b[0],
          "createBody":json.dumps(create),"changedBody":json.dumps({**create,"requests":create["requests"][:1]}),
          "acceptBody":json.dumps({"commandId":key(),"revision":1}),
          "releaseBody":json.dumps({"commandId":key(),"groupRevision":2,"itemRevision":2,"conditionNote":"sealed"}),
          "ackBody":json.dumps({"commandId":key(),"groupRevision":3,"itemRevision":3}),
          "cancelBody":json.dumps({"commandId":key(),"groupRevision":5,"itemRevision":2}),
          "confirmKey":key()}
        run_collection(Path(os.environ["BTHWANI_POSTMAN"]).resolve(),
          ROOT/"tests/journeys/contract/shopping-groups",ROOT/"backend/contracts/http/openapi.json",fixture,h.check)
    # The first Web request is created in Customer and follows the entire delivery journey.
    if os.environ.get("BTHWANI_BROWSER")=="1":
        b=seed("browser-b")
        h.stage="shopping groups browser"
        run=subprocess.run([os.environ.get("BTHWANI_NODE","node"),str(ROOT/"tests/journeys/shopping-groups/browser.cjs")],
          input=json.dumps([h.url,[operator.email,operator.password],[captain.email,captain.password],
                            [customer.email,customer.password],b[0]]),text=True,capture_output=True,timeout=240,
          env={**os.environ,"BTHWANI_WORKTREE":str(h.worktree)})
        if run.returncode: raise RuntimeError(redact_diagnostic(run.stderr[-5000:]))
        result=json.loads([line for line in run.stdout.splitlines() if line.startswith("{")][-1])
        group,first,second=(int(result[k]) for k in ("group","first","second"))
        h.check("Browser opens exact shopping evidence after failure and delayed response",result["attention"] is True)
        h.check("Browser closes the group after delivery and physical return",h.sql(
          f"SELECT count(*) FROM fulfillment.shopping_groups WHERE id={group} AND state='closed'")=="1")
        h.check("Browser retained distinct item outcomes",h.sql(
          f"SELECT count(*) FROM fulfillment.shopping_group_items WHERE group_id={group} AND "
          f"((request_id={first} AND state='delivered') OR (request_id={second} AND state='returned'))")=="2")
        h.check("The same browser request retains accepted quote, purchase, hub and customer proof",h.sql(
          f"SELECT count(*) FROM shopping.requests r "
          "JOIN shopping.quotes q ON q.request_id=r.id AND q.revision=r.accepted_quote_revision AND q.accepted_at IS NOT NULL "
          "JOIN shopping.hub_receipts h ON h.request_id=r.id "
          "JOIN shopping.confirmed_hub_purchases a ON a.request_id=r.id AND a.id=h.purchase_attempt_id "
          "JOIN fulfillment.shopping_group_proofs p ON p.request_id=r.id "
          f"WHERE r.id={first} AND r.state='delivered' AND p.group_id={group} "
          "AND p.confirmed_by=r.customer_person_id AND p.confirmed_at IS NOT NULL")=="1")
    print(f"PASS shopping groups qualification ({h.checks} checks)",flush=True)


if __name__=="__main__":
    with RuntimeHarness(Path(os.environ.get("BTHWANI_WORKTREE",ROOT)).resolve(),tmpfs=True) as harness:
        verify(harness,*(harness.register_identity(i) for i in range(1,7)))
