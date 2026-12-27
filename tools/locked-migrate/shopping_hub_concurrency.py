"""Exercise competing physical intake and grant revocation on runtime sessions."""


def verify(sql, writer, finish, wait, sleeping, check):
    site=sql("SELECT id FROM shopping.sites WHERE domain='shopping.example'")
    source = "'19999501-0000-4000-8000-000000000001'"
    hub = "'19999502-0000-4000-8000-000000000001'"
    customer = "'19999503-0000-4000-8000-000000000001'"
    sql(f"""BEGIN;
      INSERT INTO identity.people(id) VALUES(19999501),(19999502),(19999503);
      INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
        ({source},19999501),({hub},19999502),({customer},19999503);
      INSERT INTO operators.operators(id,person_id,state) VALUES(19999501,19999501,'active'),(19999502,19999502,'active');
      INSERT INTO shopping.grants(person_id,capability) VALUES(19999501,'sourcing_manage'),(19999502,'hub_receive');
      INSERT INTO geography.cities(id,country_code,name,created_by) VALUES(19999510,'YE','Hub concurrency',19999501);
      INSERT INTO geography.service_areas(id,city_id,name,created_by) VALUES(19999510,19999510,'Hub concurrency',19999501);
      COMMIT;""")
    sql(f"""DO $$ DECLARE rid bigint; cmd uuid := gen_random_uuid(); BEGIN
      SELECT id INTO rid FROM shopping.create_request_for_site({customer},gen_random_uuid(),
       'https://shopping.example/hub-concurrency','',1,'{{"kind":"manual","serviceAreaId":19999510,"address":"Street","recipientName":"Name"}}',{site});
      PERFORM shopping.issue_quote_with_estimate({source},rid,1,1,'USD',100,0,0,0,now()+interval '1 hour',now()+interval '1 day');
      PERFORM shopping.accept_quote({customer},rid,2,1);
      PERFORM shopping.begin_purchase({source},rid,3,cmd);
      PERFORM shopping.record_purchase_outcome({source},rid,4,cmd,'confirmed','PO-CONCURRENT',NULL);
    END $$;""")
    rid = sql("SELECT id FROM shopping.requests WHERE product_url='https://shopping.example/hub-concurrency'")
    receipt = f"SELECT shopping.record_hub_receipt({hub},{rid},5,'sealed');"
    first = writer("BEGIN; SET LOCAL ROLE scope_runtime; " + receipt + " SELECT pg_sleep(3); COMMIT;")
    wait(lambda: sleeping() == "1")
    replay = writer("SET ROLE scope_runtime; " + receipt)
    conflict = writer(f"SET ROLE scope_runtime; SELECT shopping.record_hub_receipt({hub},{rid},5,'damaged');")
    a, b, c = finish(first), finish(replay), finish(conflict)
    check("Concurrent hub receipt replays one physical intake", a[0] == b[0] == 0 and b[1].strip() == "6"
          and sql(f"SELECT count(*) FROM shopping.hub_receipts WHERE request_id={rid} AND from_revision=5") == "1")
    check("Conflicting hub receipt cannot overwrite evidence", c[0] != 0
          and sql(f"SELECT condition_note FROM shopping.hub_receipts WHERE request_id={rid}") == "sealed")
    held = writer("BEGIN; SET LOCAL ROLE scope_runtime; " + receipt + " SELECT pg_sleep(3); COMMIT;")
    wait(lambda: sleeping() == "1")
    revoke = writer("UPDATE shopping.grants SET revoked_at=clock_timestamp() WHERE person_id=19999502 AND capability='hub_receive';")
    wait(lambda: sql("SELECT count(*) FROM pg_stat_activity WHERE pid<>pg_backend_pid() AND wait_event_type='Lock' "
                     "AND query LIKE '%UPDATE shopping.grants SET revoked_at%'") == "1")
    d, e = finish(held), finish(revoke)
    check("Revocation waits for intake authorization locks", d[0] == e[0] == 0
          and sql(f"SELECT state||':'||revision FROM shopping.requests WHERE id={rid}") == "received_hub:6")
    denied = finish(writer("SET ROLE scope_runtime; " + receipt))
    check("Revoked hub grant cannot replay", denied[0] != 0 and "access denied" in denied[2])
