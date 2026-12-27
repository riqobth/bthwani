"""Verify shopping group claims, physical release and nonblocking candidate reads."""


def verify(sql, writer, finish, wait, sleeping, check):
    site=sql("SELECT id FROM shopping.sites WHERE domain='shopping.example'")
    cap = "'19999701-0000-4000-8000-000000000001'"
    op = "'19999702-0000-4000-8000-000000000001'"
    customer = "'19999703-0000-4000-8000-000000000001'"
    reviewer = "'19999603-0000-4000-8000-000000000001'"
    publisher = "'19999602-0000-4000-8000-000000000001'"
    sql(f"""BEGIN;
      INSERT INTO identity.people(id) VALUES(19999701),(19999702),(19999703),(19999704);
      INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
       ({cap},19999701),({op},19999702),({customer},19999703);
      INSERT INTO operators.operators(id,person_id,state) VALUES(19999702,19999702,'active');
      INSERT INTO fulfillment.captains(person_id,active,available_until)
       VALUES(19999701,true,now()+interval '1 hour');
      INSERT INTO shopping.grants(person_id,capability) VALUES
       (19999702,'sourcing_manage'),(19999702,'hub_receive'),(19999702,'group_assign');
      INSERT INTO fulfillment.vehicle_assignment_operators(person_id,active) VALUES(19999602,true);
      INSERT INTO merchants.merchants(id,person_id,state) VALUES(19999704,19999704,'active');
      INSERT INTO merchants.stores(id,name) VALUES(19999710,'Synthetic group experience');
      INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES(19999710,19999704);
      INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
       VALUES(19999711,gen_random_uuid(),19999703,19999710,'completed','USD',100);
      INSERT INTO fulfillment.deliveries(order_id,captain_id,stage) VALUES(19999711,19999701,'delivered');
      INSERT INTO geography.cities(id,country_code,name,created_by) VALUES(19999712,'YE','Group city',19999702);
      INSERT INTO geography.service_areas(id,city_id,name,created_by) VALUES(19999712,19999712,'Group area',19999702);
      DO $$ DECLARE v jsonb; vid bigint; doc jsonb; svc text; ver bigint; BEGIN
       v:=fulfillment.register_vehicle({cap},gen_random_uuid(),'car','GROUP-CONCURRENT','Synthetic','white');
       vid:=(v->>'id')::bigint;
       PERFORM fulfillment.review_registered_vehicle({reviewer},gen_random_uuid(),vid,
        (v->>'revision')::bigint,'verified','ok','concurrency_test','GROUPCONCURRENT',NULL);
       PERFORM fulfillment.select_registered_vehicle({cap},gen_random_uuid(),vid,0);
       doc:=fulfillment.submit_captain_assignment_document({cap},gen_random_uuid(),vid,1,
        'vehicle_registration','GROUP-REG',current_date+30,0);
       PERFORM fulfillment.review_assignment_document({reviewer},gen_random_uuid(),
        (doc->>'id')::bigint,(doc->>'revision')::bigint,'verified','ok');
       FOREACH svc IN ARRAY ARRAY['store','ride','parcel'] LOOP
        SELECT version INTO ver FROM fulfillment.vehicle_service_policy_heads WHERE service=svc;
        IF ver=0 THEN
         PERFORM fulfillment.publish_vehicle_service_policy({publisher},gen_random_uuid(),svc,0,
          '{{"vehicleTypes":["car"],"documents":[],"timeZone":"UTC"}}');
        END IF;
       END LOOP;
       IF NOT (SELECT active FROM fulfillment.vehicle_assignment_activation WHERE id=1) THEN
        PERFORM fulfillment.activate_vehicle_assignment({publisher},gen_random_uuid(),
         (SELECT revision FROM fulfillment.vehicle_assignment_activation WHERE id=1));
       END IF;
      END $$;
      COMMIT;""")
    sql(f"""DO $$ DECLARE rid bigint; cmd uuid; BEGIN
      SELECT id INTO rid FROM shopping.create_request_for_site({customer},gen_random_uuid(),
       'https://shopping.example/group-concurrent','',1,'{{"kind":"manual","serviceAreaId":19999712,"address":"Street","recipientName":"Name"}}',{site});
      PERFORM shopping.issue_quote_with_estimate({op},rid,1,1,'USD',100,0,0,0,now()+interval '1 hour',now()+interval '1 day');
      PERFORM shopping.accept_quote({customer},rid,2,1);
      cmd:=gen_random_uuid();
      PERFORM shopping.begin_purchase({op},rid,3,cmd);
      PERFORM shopping.record_purchase_outcome({op},rid,4,cmd,'confirmed','GROUP-PO',NULL);
      PERFORM shopping.record_hub_receipt({op},rid,5,'sealed');
    END $$;""")
    rid=sql("SELECT id FROM shopping.requests WHERE product_url='https://shopping.example/group-concurrent'")
    vehicle=sql("SELECT id FROM fulfillment.registered_vehicles WHERE captain_person_id=19999701")
    selection=sql("SELECT revision FROM fulfillment.vehicle_registry_selections WHERE captain_person_id=19999701")
    held=writer(f"BEGIN; SET LOCAL ROLE scope_runtime; SELECT shopping.list_group_candidates({op}); SELECT pg_sleep(3); COMMIT;")
    wait(lambda:sleeping()=="1")
    update=finish(writer("SET lock_timeout='500ms'; UPDATE fulfillment.captains "
                         "SET available_until=now()+interval '2 hours' WHERE person_id=19999701;"))
    a=finish(held)
    check("Candidate preview does not lock Captain availability or registry writes",a[0]==update[0]==0)
    create=(f"SELECT shopping.create_group({op},'19999702-0000-4000-8000-000000000002',19999701,"
            f"{vehicle},{selection},1,'[{{\"id\":{rid},\"revision\":6}}]');")
    held=writer("BEGIN; SET LOCAL ROLE scope_runtime; "+create+" SELECT pg_sleep(3); COMMIT;")
    wait(lambda:sleeping()=="1")
    replay=writer("SET ROLE scope_runtime; "+create)
    conflict=writer("SET ROLE scope_runtime; "+create.replace("000000000002","000000000003"))
    a,b,c=finish(held),finish(replay),finish(conflict)
    check("Concurrent group creation replays once and rejects overlapping commands",a[0]==b[0]==0 and c[0]!=0
          and sql(f"SELECT count(*) FROM fulfillment.shopping_group_items WHERE request_id={rid}")=="1")
    gid=sql(f"SELECT group_id FROM fulfillment.shopping_group_items WHERE request_id={rid}")
    accept=f"SELECT shopping.respond_group({cap},'19999701-0000-4000-8000-000000000004',{gid},1,'accept');"
    held=writer("BEGIN; SET LOCAL ROLE scope_runtime; "+accept+" SELECT pg_sleep(3); COMMIT;")
    wait(lambda:sleeping()=="1")
    replay=writer("SET ROLE scope_runtime; "+accept)
    a,b=finish(held),finish(replay)
    check("Concurrent acceptance creates exactly one shared reservation",a[0]==b[0]==0 and
          sql(f"SELECT count(*) FROM fulfillment.vehicle_assignment_reservations WHERE kind='shopping' AND task_id={gid}")=="1")
    release=f"SELECT shopping.act_group_item({op},'19999702-0000-4000-8000-000000000005',{gid},{rid},2,2,'release','sealed');"
    held=writer("BEGIN; SET LOCAL ROLE scope_runtime; "+release+" SELECT pg_sleep(3); COMMIT;")
    wait(lambda:sleeping()=="1")
    cancel=writer(f"SET ROLE scope_runtime; SELECT shopping.cancel_group_item({op},gen_random_uuid(),{gid},{rid},2,2);")
    revoke=writer("UPDATE shopping.grants SET revoked_at=clock_timestamp() WHERE person_id=19999702 AND capability='hub_receive';")
    wait(lambda:sql("SELECT count(*) FROM pg_stat_activity WHERE pid<>pg_backend_pid() AND wait_event_type='Lock' "
                    "AND query LIKE '%UPDATE shopping.grants SET revoked_at%'")=="1")
    a,b,c=finish(held),finish(cancel),finish(revoke)
    check("Physical release prevents cancellation and serializes grant revocation",a[0]==c[0]==0 and b[0]!=0
          and sql(f"SELECT state FROM fulfillment.shopping_group_items WHERE group_id={gid} AND request_id={rid}")=="release_pending")
    denied=finish(writer("SET ROLE scope_runtime; "+release))
    check("Revoked hub grant cannot replay physical release",denied[0]!=0 and "access denied" in denied[2])
