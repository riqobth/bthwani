-- Verify physical intake is authorized, bound to purchase evidence and replayable.
BEGIN;
-- Synthetic approved site for this isolated fixture.
INSERT INTO shopping.sites(name,domain,active) VALUES ('Synthetic site','shopping.example',true) ON CONFLICT(domain) DO NOTHING;
INSERT INTO identity.people(id) VALUES (993001),(993002),(993003),(993004);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('a0000000-0000-4000-8000-000000000041',993001),
 ('a0000000-0000-4000-8000-000000000042',993002),
 ('a0000000-0000-4000-8000-000000000043',993003),
 ('a0000000-0000-4000-8000-000000000044',993004);
INSERT INTO operators.operators(id,person_id,state) VALUES
 (993001,993001,'active'),(993002,993002,'active'),(993004,993004,'active');
INSERT INTO shopping.grants(person_id,capability) VALUES
 (993001,'sourcing_manage'),(993002,'hub_receive'),(993004,'hub_receive');
INSERT INTO geography.cities(id,country_code,name,created_by) VALUES (993000,'YE','Hub city',993001);
INSERT INTO geography.service_areas(id,city_id,name,created_by) VALUES (993000,993000,'Hub area',993001);
INSERT INTO shopping.requests(customer_person_id,product_url,quantity,state,purchase_ref,revision)
 VALUES (993003,'https://example.com/legacy',1,'purchased','unverified',6);
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
 approved_site bigint := (SELECT (value->>'id')::bigint FROM jsonb_array_elements(shopping.list_sites(NULL,false)) WHERE value->>'domain'='shopping.example');
 source uuid := 'a0000000-0000-4000-8000-000000000041';
 hub uuid := 'a0000000-0000-4000-8000-000000000042';
 other_hub uuid := 'a0000000-0000-4000-8000-000000000044';
 customer uuid := 'a0000000-0000-4000-8000-000000000043';
 rid bigint;
 legacy bigint;
 command uuid := gen_random_uuid();
BEGIN
 IF has_function_privilege(current_user,'shopping.lock_hub_actor(uuid)','EXECUTE') THEN
  RAISE EXCEPTION 'private grant helper exposed';
 END IF;
 SELECT id INTO legacy FROM shopping.list_hub_requests(hub) WHERE product_url='https://example.com/legacy';
 IF NOT EXISTS (SELECT FROM shopping.list_hub_requests(hub) WHERE id=legacy AND NOT purchase_verified) THEN
  RAISE EXCEPTION 'legacy purchase presented as verified'; END IF;
 BEGIN
  PERFORM shopping.record_hub_receipt(hub,legacy,6,'sealed');
  RAISE EXCEPTION 'unverified historical purchase accepted';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL; END;
 BEGIN
  PERFORM * FROM shopping.list_hub_requests(source);
  RAISE EXCEPTION 'sourcing grant exposed hub queue';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 SELECT id INTO rid FROM shopping.create_request_for_site(customer,gen_random_uuid(),
  'https://shopping.example/hub','blue',2,'{"kind":"manual","serviceAreaId":993000,"address":"Private street","recipientName":"Name"}',approved_site);
 PERFORM shopping.issue_quote_with_estimate(source,rid,1,1,'USD',100,0,0,0,now()+interval '1 hour',now()+interval '1 day');
 PERFORM shopping.accept_quote(customer,rid,2,1);
 PERFORM shopping.begin_purchase(source,rid,3,command);
 PERFORM shopping.record_purchase_outcome(source,rid,4,command,'confirmed','PO-HUB',NULL);
 IF NOT EXISTS (SELECT FROM shopping.list_hub_requests(hub) WHERE id=rid AND purchase_ref='PO-HUB' AND purchase_verified AND received_at IS NULL) THEN
  RAISE EXCEPTION 'hub purchase reference missing'; END IF;
 BEGIN
  PERFORM shopping.record_hub_receipt(source,rid,5,'sealed');
  RAISE EXCEPTION 'sourcing grant recorded receipt';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  PERFORM shopping.record_hub_receipt(hub,rid,5,' ');
  RAISE EXCEPTION 'empty condition accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
  PERFORM shopping.record_hub_receipt(hub,rid,4,'sealed');
  RAISE EXCEPTION 'stale revision accepted';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL; END;
 IF shopping.record_hub_receipt(hub,rid,5,' sealed ')<>6 OR
    shopping.record_hub_receipt(hub,rid,5,'sealed')<>6 THEN RAISE EXCEPTION 'receipt replay failed'; END IF;
 BEGIN
  PERFORM shopping.record_hub_receipt(hub,rid,5,'damaged');
  RAISE EXCEPTION 'conflicting condition accepted';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL; END;
 BEGIN
  PERFORM shopping.record_hub_receipt(other_hub,rid,5,'sealed');
  RAISE EXCEPTION 'other operator replayed receipt';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL; END;
 IF NOT EXISTS (SELECT FROM shopping.list_hub_requests(hub) WHERE id=rid AND state='received_hub'
   AND revision=6 AND condition_note='sealed' AND from_revision=5 AND received_at IS NOT NULL) THEN
  RAISE EXCEPTION 'durable receipt missing'; END IF;
END;
$$;
RESET ROLE;
UPDATE shopping.grants SET revoked_at=clock_timestamp() WHERE person_id=993002 AND capability='hub_receive';
SET LOCAL ROLE scope_runtime;
DO $$
BEGIN
 BEGIN
  PERFORM * FROM shopping.list_hub_requests('a0000000-0000-4000-8000-000000000042');
  RAISE EXCEPTION 'revoked hub grant still reads';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  PERFORM shopping.record_hub_receipt('a0000000-0000-4000-8000-000000000042',1,5,'sealed');
  RAISE EXCEPTION 'revoked hub grant still writes';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END;
$$;
ROLLBACK;
