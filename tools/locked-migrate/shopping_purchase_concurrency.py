"""Qualify serialized purchase intents and outcome reconciliation."""
def verify(sql, writer, finish, wait, sleeping, check):
    site=sql("SELECT id FROM shopping.sites WHERE domain='shopping.example'")
    op="'19999301-0000-4000-8000-000000000001'"
    customer="'19999302-0000-4000-8000-000000000001'"
    command="'19999303-0000-4000-8000-000000000001'"
    other="'19999303-0000-4000-8000-000000000002'"
    sql(f"""BEGIN;
      INSERT INTO identity.people(id) VALUES(19999301),(19999302);
      INSERT INTO geography.cities(id,country_code,name,created_by) VALUES(19999310,'YE','Synthetic 19999310',19999301);
      INSERT INTO geography.service_areas(id,city_id,name,created_by) VALUES(19999310,19999310,'Synthetic area 19999310',19999301);
      INSERT INTO identity.identity_links(provider_subject,person_id) VALUES({op},19999301),({customer},19999302);
      INSERT INTO operators.operators(id,person_id,state) VALUES(19999301,19999301,'active');
      INSERT INTO shopping.grants(person_id,capability) VALUES(19999301,'sourcing_manage');
      SELECT id FROM shopping.create_request_for_site({customer},'19999304-0000-4000-8000-000000000001','https://shopping.example/concurrency','',1,jsonb_build_object('kind','manual','serviceAreaId',19999310,'address','Synthetic street','recipientName','Synthetic customer'),{site});
      COMMIT;""")
    rid=sql("SELECT id FROM shopping.requests WHERE customer_person_id=19999302")
    sql(f"""SELECT shopping.issue_quote_with_estimate({op},{rid},1,1,'USD',5000,0,0,0,now()+interval '1 hour',now()+interval '1 day');
      SELECT shopping.accept_quote({customer},{rid},2,1);""")
    def begin(key):
        return f"SELECT shopping.begin_purchase({op},{rid},3,{key});"
    first=writer("BEGIN; SET LOCAL ROLE scope_runtime; "+begin(command)+" SELECT pg_sleep(3); COMMIT;")
    wait(lambda:sleeping()=="1")
    replay=writer("SET ROLE scope_runtime; "+begin(command))
    competing=writer("SET ROLE scope_runtime; "+begin(other))
    a,b,c=finish(first),finish(replay),finish(competing)
    check("Concurrent purchase intent replays without a second purchase",a[0]==b[0]==0 and b[1].strip()=="4" and
          sql(f"SELECT count(*) FROM shopping.purchase_attempts WHERE request_id={rid}")=="1")
    check("Competing purchase intent is rejected",c[0]!=0 and "Purchase requires" in c[2])
    unknown=f"SELECT shopping.record_purchase_outcome({op},{rid},4,{command},'unknown',NULL,'timeout');"
    first=writer("BEGIN; SET LOCAL ROLE scope_runtime; "+unknown+" SELECT pg_sleep(3); COMMIT;")
    wait(lambda:sleeping()=="1")
    replay=writer("SET ROLE scope_runtime; "+unknown)
    a,b=finish(first),finish(replay)
    check("Concurrent unknown outcome replays one durable event",a[0]==b[0]==0 and b[1].strip()=="5" and
          sql(f"SELECT count(*) FROM shopping.purchase_events e JOIN shopping.purchase_attempts a ON a.id=e.attempt_id WHERE a.request_id={rid}")=="1")
