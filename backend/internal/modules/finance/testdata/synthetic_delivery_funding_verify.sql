-- Disposable database only.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.people(id) VALUES(930001),(930002);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000930001',930001),('00000000-0000-4000-8000-000000930002',930002);
INSERT INTO operators.operators(id,person_id,state) VALUES(930002,930002,'active');
INSERT INTO merchants.stores(id,name) VALUES(930001,'Synthetic Store');
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,handover_method,
 delivery_service_area_id,delivery_city_name,delivery_service_area_name,delivery_address,recipient_name)
 OVERRIDING SYSTEM VALUE
 SELECT n,gen_random_uuid(),930001,930001,'pending','YER',1000,'delivery',930001,'City','Area','Address','Recipient'
 FROM generate_series(930101,930103) n;
SET LOCAL session_replication_role=origin;
DO $test$
DECLARE op uuid:='00000000-0000-4000-8000-000000930002'; customer uuid:='00000000-0000-4000-8000-000000930001';
 req uuid:=gen_random_uuid(); q jsonb;
BEGIN
 IF finance.operator_synthetic_delivery_budget(op) IS DISTINCT FROM 'null'::jsonb THEN RAISE EXCEPTION 'Unseeded funding available'; END IF;
 IF has_function_privilege('scope_runtime','finance.reserve_synthetic_delivery_funding(bigint,text,integer,bigint)','EXECUTE')
  OR has_function_privilege('scope_runtime','finance.release_synthetic_delivery_funding(bigint)','EXECUTE')
  OR has_table_privilege('scope_runtime','finance.synthetic_delivery_sponsorships','INSERT')
 THEN RAISE EXCEPTION 'Funding authority too broad'; END IF;
 INSERT INTO finance.synthetic_delivery_budgets VALUES('local-delivery-subscription-v1','YER');
 INSERT INTO finance.synthetic_delivery_budget_revisions(scope,revision,cap_minor) VALUES('local-delivery-subscription-v1',1,1000);
 IF finance.operator_synthetic_delivery_budget(customer)<>'404'::jsonb THEN RAISE EXCEPTION 'Unauthorized read'; END IF;
 IF finance.set_synthetic_delivery_budget(customer,req,1,900)<>'404'::jsonb THEN RAISE EXCEPTION 'Unauthorized write'; END IF;
 q:=finance.set_synthetic_delivery_budget(op,req,1,900);
 IF q->>'revision'<>'2' OR q->>'capMinor'<>'900' OR finance.set_synthetic_delivery_budget(op,req,1,900)<>q
 THEN RAISE EXCEPTION 'Budget replay failed %',q; END IF;
 BEGIN
  PERFORM finance.set_synthetic_delivery_budget(op,req,1,800);
  RAISE EXCEPTION 'Changed replay accepted';
 EXCEPTION WHEN SQLSTATE 'BT013' THEN NULL; END;
 PERFORM finance.reserve_synthetic_delivery_funding(930101,'YER',2,600);
 PERFORM finance.reserve_synthetic_delivery_funding(930101,'YER',2,600);
 BEGIN
  PERFORM finance.reserve_synthetic_delivery_funding(930102,'YER',2,301);
  RAISE EXCEPTION 'Budget exceeded';
 EXCEPTION WHEN SQLSTATE 'BT015' THEN NULL; END;
 BEGIN
  PERFORM finance.reserve_synthetic_delivery_funding(930102,'USD',2,1);
  RAISE EXCEPTION 'Currency mismatch accepted';
 EXCEPTION WHEN SQLSTATE 'BT015' THEN NULL; END;
 BEGIN
  PERFORM finance.set_synthetic_delivery_budget(op,gen_random_uuid(),2,599);
  RAISE EXCEPTION 'Reserved budget reduced';
 EXCEPTION WHEN SQLSTATE 'BT013' THEN NULL; END;
 PERFORM finance.release_synthetic_delivery_funding(930101);
 PERFORM finance.release_synthetic_delivery_funding(930101);
 PERFORM finance.reserve_synthetic_delivery_funding(930102,'YER',2,900);
 q:=finance.operator_synthetic_delivery_budget(op);
 IF q->>'reservedMinor'<>'900' THEN RAISE EXCEPTION 'Release accounting failed %',q; END IF;
 BEGIN
  PERFORM finance.reserve_synthetic_delivery_funding(930101,'YER',2,600);
  RAISE EXCEPTION 'Released funding reused';
 EXCEPTION WHEN SQLSTATE 'BT015' THEN NULL; END;
 BEGIN
  DELETE FROM finance.synthetic_delivery_sponsorship_releases;
  RAISE EXCEPTION 'Evidence removed';
 EXCEPTION WHEN object_not_in_prerequisite_state THEN NULL; END;
END $test$;
ROLLBACK;
