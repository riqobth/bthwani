\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (99501),(99502),(99503),(99504);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('99501000-0000-4000-8000-000000000001',99501),
 ('99502000-0000-4000-8000-000000000001',99502),
 ('99503000-0000-4000-8000-000000000001',99503),
 ('99504000-0000-4000-8000-000000000001',99504);
INSERT INTO operators.operators(id,person_id,state) VALUES (99503,99503,'active'),(99504,99504,'active');
DO $$
DECLARE c uuid:='99501000-0000-4000-8000-000000000001'; o uuid:='99502000-0000-4000-8000-000000000001';
 op uuid:='99503000-0000-4000-8000-000000000001'; k uuid:=gen_random_uuid(); r jsonb; m jsonb; id bigint;
 page jsonb; older jsonb; other_id bigint; rev bigint; sent jsonb; i integer;
 dual_key uuid:=gen_random_uuid(); dual_customer jsonb; dual_operator jsonb;
 quota_actor uuid:='99504000-0000-4000-8000-000000000001'; quota_id bigint; quota_key uuid:=gen_random_uuid(); quota_receipt jsonb;
BEGIN
 ASSERT NOT has_table_privilege('scope_runtime','logistics.service_correspondence_messages','SELECT,INSERT,UPDATE,DELETE');
 ASSERT NOT has_function_privilege('scope_runtime','logistics.service_correspondence_json(logistics.service_correspondence_messages)','EXECUTE');
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 PERFORM logistics.save_service_policy(op,'correspondence_test',0,'Test',true,false,ARRAY[]::text[],'Terms','Cancel');
 r:=logistics.create_service_request(c,gen_random_uuid(),'correspondence_test',1,'Request',NULL,NULL,NULL,NULL,NULL,NULL);
 id:=(r->>'id')::bigint;
 ASSERT logistics.service_correspondence(o,id,false,NULL) IS NULL;
 ASSERT logistics.service_correspondence(c,id,true,NULL) IS NULL;
 ASSERT logistics.send_service_correspondence(o,id,false,k,'Text') IS NULL;
 m:=logistics.send_service_correspondence(c,id,false,k,'Text');
 ASSERT m->>'role'='customer' AND m->>'body'='Text' AND (m->>'serviceRequestId')::bigint=id;
 ASSERT logistics.send_service_correspondence(c,id,false,k,'Text')=m;
 BEGIN
  PERFORM logistics.send_service_correspondence(c,id,false,k,'Changed');
  ASSERT false,'conflicting replay';
 EXCEPTION WHEN SQLSTATE 'P0409' THEN NULL; END;
 ASSERT logistics.send_service_correspondence(op,id,true,k,'Reply')->>'role'='operator';
 ASSERT jsonb_array_length(logistics.service_correspondence(c,id,false,NULL)->'items')=2;
 ASSERT jsonb_array_length(logistics.service_correspondence(c,id,false,(m->>'id')::bigint)->'items')=0;
 FOR i IN 1..52 LOOP
  PERFORM logistics.send_service_correspondence(c,id,false,gen_random_uuid(),'Message '||i);
 END LOOP;
 page:=logistics.service_correspondence(c,id,false,NULL);
 ASSERT jsonb_array_length(page->'items')=50 AND (page->>'more')::boolean;
 older:=logistics.service_correspondence(c,id,false,(page->'items'->49->>'id')::bigint);
 ASSERT jsonb_array_length(older->'items')=4 AND NOT (older->>'more')::boolean;
 r:=logistics.create_service_request(c,gen_random_uuid(),'correspondence_test',1,'Execution',NULL,NULL,NULL,NULL,NULL,NULL);
 other_id:=(r->>'id')::bigint;
 ASSERT logistics.service_correspondence(c,other_id,false,NULL)->'items'='[]'::jsonb, 'new request excludes other requests';
 r:=logistics.quote_service_request(op,other_id,1,gen_random_uuid(),100,'YER','Scope',clock_timestamp()+interval '1 hour');
 r:=logistics.accept_service_quote(c,other_id,(r->>'revision')::bigint);
 rev:=(r->>'revision')::bigint;
 sent:=logistics.record_service_execution(op,other_id,rev,gen_random_uuid(),'start');
 sent:=logistics.send_service_correspondence(c,other_id,false,k,'In progress');
 PERFORM logistics.record_service_execution(op,other_id,rev+1,gen_random_uuid(),'complete');
 ASSERT logistics.send_service_correspondence(c,other_id,false,k,'In progress')=sent;
 ASSERT logistics.service_correspondence(c,other_id,false,NULL) IS NOT NULL;
 BEGIN
  PERFORM logistics.send_service_correspondence(c,other_id,false,gen_random_uuid(),'Late');
  ASSERT false,'completed request';
 EXCEPTION WHEN SQLSTATE 'P0409' THEN NULL; END;
 BEGIN
  PERFORM logistics.send_service_correspondence(c,id,false,gen_random_uuid(),repeat('x',1001));
  ASSERT false,'long message';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 EXECUTE 'RESET ROLE';
 UPDATE operators.operators SET state='suspended' WHERE person_id=99503;
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 ASSERT logistics.service_correspondence(op,id,true,NULL) IS NULL;
 ASSERT logistics.send_service_correspondence(op,id,true,k,'Reply') IS NULL;
 PERFORM logistics.cancel_service_request(c,id,1);
 ASSERT logistics.send_service_correspondence(c,id,false,k,'Text')=m;
 ASSERT logistics.service_correspondence(c,id,false,NULL) IS NOT NULL;
 BEGIN
  PERFORM logistics.send_service_correspondence(c,id,false,gen_random_uuid(),'Late');
  ASSERT false,'closed request';
 EXCEPTION WHEN SQLSTATE 'P0409' THEN NULL; END;
 -- The same person shares a rolling quota across requests and roles.
 r:=logistics.create_service_request(quota_actor,gen_random_uuid(),'correspondence_test',1,'Quota',NULL,NULL,NULL,NULL,NULL,NULL);
 quota_id:=(r->>'id')::bigint;
 dual_customer:=logistics.send_service_correspondence(quota_actor,quota_id,false,dual_key,'Customer role');
 dual_operator:=logistics.send_service_correspondence(quota_actor,quota_id,true,dual_key,'Operator role');
 ASSERT dual_customer->>'role'='customer' AND dual_operator->>'role'='operator', 'same person and key remain role-scoped';
 ASSERT logistics.send_service_correspondence(quota_actor,quota_id,false,dual_key,'Customer role')=dual_customer;
 ASSERT logistics.send_service_correspondence(quota_actor,quota_id,true,dual_key,'Operator role')=dual_operator;
 r:=logistics.create_service_request(c,gen_random_uuid(),'correspondence_test',1,'Quota other request',NULL,NULL,NULL,NULL,NULL,NULL);
 other_id:=(r->>'id')::bigint;
 FOR i IN 1..117 LOOP
  PERFORM logistics.send_service_correspondence(quota_actor,other_id,true,gen_random_uuid(),'Operator '||i);
 END LOOP;
 quota_receipt:=logistics.send_service_correspondence(quota_actor,quota_id,false,quota_key,'Last');
 ASSERT logistics.send_service_correspondence(quota_actor,quota_id,false,quota_key,'Last')=quota_receipt;
 BEGIN
  PERFORM logistics.send_service_correspondence(quota_actor,quota_id,false,gen_random_uuid(),'Over');
  ASSERT false,'quota exceeded';
 EXCEPTION WHEN SQLSTATE 'P0429' THEN NULL; END;
 ASSERT logistics.send_service_correspondence(c,quota_id,false,gen_random_uuid(),'Foreign') IS NULL;
 EXECUTE 'RESET ROLE';
 -- Move one synthetic historical message outside the rolling hour.
 UPDATE logistics.service_correspondence_messages m SET sent_at=clock_timestamp()-interval '2 hours'
  WHERE m.id=(SELECT min(h.id) FROM logistics.service_correspondence_messages h WHERE h.actor_id=99504);
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 ASSERT logistics.send_service_correspondence(quota_actor,quota_id,false,gen_random_uuid(),'After window') IS NOT NULL;
END;
$$;
ROLLBACK;
