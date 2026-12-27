-- Verify the application role cannot bypass purchase intent or resolve another command.
BEGIN;
-- Synthetic approved site for this isolated fixture.
INSERT INTO shopping.sites(name,domain,active) VALUES ('Synthetic site','shopping.example',true) ON CONFLICT(domain) DO NOTHING;
INSERT INTO identity.people(id) VALUES (992911),(992912),(992913);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('a0000000-0000-4000-8000-000000000011',992911),
 ('a0000000-0000-4000-8000-000000000012',992912),
 ('a0000000-0000-4000-8000-000000000013',992913);
INSERT INTO operators.operators(id,person_id,state) VALUES (992911,992911,'active');
INSERT INTO shopping.grants(person_id,capability) VALUES (992911,'sourcing_manage');
INSERT INTO geography.cities(id,country_code,name,created_by) VALUES (992920,'YE','Synthetic 992920',992911);
INSERT INTO geography.service_areas(id,city_id,name,created_by) VALUES (992920,992920,'Synthetic area 992920',992911);
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
 approved_site bigint := (SELECT (value->>'id')::bigint FROM jsonb_array_elements(shopping.list_sites(NULL,false)) WHERE value->>'domain'='shopping.example');
 op uuid := 'a0000000-0000-4000-8000-000000000011';
 customer uuid := 'a0000000-0000-4000-8000-000000000012';
 other uuid := 'a0000000-0000-4000-8000-000000000013';
 key uuid := 'b0000000-0000-4000-8000-000000000011';
 command uuid := 'c0000000-0000-4000-8000-000000000011';
 second_command uuid := 'c0000000-0000-4000-8000-000000000012';
 rid bigint;
BEGIN
 SELECT id INTO rid FROM shopping.create_request_for_site(customer,key,'https://shopping.example/item','blue',1,jsonb_build_object('kind','manual','serviceAreaId',992920,'address','Synthetic street','recipientName','Synthetic customer'),approved_site);
 PERFORM shopping.issue_quote_with_estimate(op,rid,1,1,'USD',5000,0,0,0,
   clock_timestamp()+interval '1 hour',clock_timestamp()+interval '1 day');
 PERFORM shopping.accept_quote(customer,rid,2,1);
 BEGIN
  PERFORM shopping.begin_purchase(other,rid,3,command);
  RAISE EXCEPTION 'ungranted purchase started';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 BEGIN
  PERFORM * FROM shopping.operator_purchase(customer,rid);
  RAISE EXCEPTION 'customer read private purchase';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 BEGIN
  PERFORM shopping.record_purchase_outcome(op,rid,3,command,'confirmed','SYNTH-1',NULL);
  RAISE EXCEPTION 'outcome without intent succeeded';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL;
 END;
 IF shopping.begin_purchase(op,rid,3,command)<>4 OR shopping.begin_purchase(op,rid,3,command)<>4 THEN
  RAISE EXCEPTION 'purchase intent replay failed';
 END IF;
 IF NOT EXISTS(SELECT FROM shopping.operator_purchase(op,rid) WHERE command_id=command AND status='pending') THEN
  RAISE EXCEPTION 'purchase intent readback failed';
 END IF;
 BEGIN
  PERFORM shopping.begin_purchase(op,rid,4,second_command);
  RAISE EXCEPTION 'second purchase started while pending';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL;
 END;
 BEGIN
  PERFORM shopping.record_purchase_outcome(op,rid,4,second_command,'confirmed','SYNTH-1',NULL);
  RAISE EXCEPTION 'wrong command resolved';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL;
 END;
 IF shopping.record_purchase_outcome(op,rid,4,command,'unknown',NULL,'timeout')<>5
  OR shopping.record_purchase_outcome(op,rid,4,command,'unknown',NULL,'timeout')<>5 THEN
  RAISE EXCEPTION 'unknown outcome replay failed';
 END IF;
 BEGIN
  PERFORM shopping.begin_purchase(op,rid,5,second_command);
  RAISE EXCEPTION 'unknown purchase was retried';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL;
 END;
 BEGIN
  PERFORM shopping.issue_quote_with_estimate(op,rid,5,2,'USD',6000,0,0,0,
   clock_timestamp()+interval '1 hour',clock_timestamp()+interval '1 day');
  RAISE EXCEPTION 'unknown purchase was requoted';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL;
 END;
 IF shopping.record_purchase_outcome(op,rid,5,command,'confirmed','SYNTH-1',NULL)<>6
  OR shopping.record_purchase_outcome(op,rid,5,command,'confirmed','SYNTH-1',NULL)<>6 THEN
  RAISE EXCEPTION 'confirmed outcome replay failed';
 END IF;
 BEGIN
  PERFORM shopping.record_purchase_outcome(op,rid,5,command,'confirmed','SYNTH-2',NULL);
  RAISE EXCEPTION 'changed outcome replay succeeded';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL;
 END;
 IF NOT EXISTS(SELECT FROM shopping.operator_purchase(op,rid) WHERE command_id=command AND status='confirmed' AND external_ref='SYNTH-1') THEN
  RAISE EXCEPTION 'confirmed purchase readback failed';
 END IF;
 -- A verified failure permits a new quote and requires fresh customer consent.
 SELECT id INTO rid FROM shopping.create_request_for_site(customer,'b0000000-0000-4000-8000-000000000012',
   'https://shopping.example/item2','',1,jsonb_build_object('kind','manual','serviceAreaId',992920,'address','Synthetic street','recipientName','Synthetic customer'),approved_site);
 PERFORM shopping.issue_quote_with_estimate(op,rid,1,1,'USD',5000,0,0,0,
   clock_timestamp()+interval '1 hour',clock_timestamp()+interval '1 day');
 PERFORM shopping.accept_quote(customer,rid,2,1);
 PERFORM shopping.begin_purchase(op,rid,3,second_command);
 PERFORM shopping.record_purchase_outcome(op,rid,4,second_command,'failed',NULL,'not_purchased');
 PERFORM shopping.issue_quote_with_estimate(op,rid,5,2,'USD',6000,0,0,0,
   clock_timestamp()+interval '1 hour',clock_timestamp()+interval '1 day');
 BEGIN
  PERFORM shopping.begin_purchase(op,rid,6,gen_random_uuid());
  RAISE EXCEPTION 'replacement quote did not require consent';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL;
 END;
 PERFORM shopping.accept_quote(customer,rid,6,2);
 IF shopping.begin_purchase(op,rid,7,gen_random_uuid())<>8 THEN RAISE EXCEPTION 'new consent failed'; END IF;
END;
$$;
RESET ROLE;
-- A historical request can contain consent to a superseded quote. It must
-- never authorize a new purchase, even when its state says accepted.
DO $$
DECLARE
 approved_site bigint := (SELECT (value->>'id')::bigint FROM jsonb_array_elements(shopping.list_sites(NULL,false)) WHERE value->>'domain'='shopping.example'); rid bigint;
BEGIN
 SELECT id INTO rid FROM shopping.create_request_for_site('a0000000-0000-4000-8000-000000000012',
  'b0000000-0000-4000-8000-000000000013','https://shopping.example/legacy','',1,jsonb_build_object('kind','manual','serviceAreaId',992920,'address','Synthetic street','recipientName','Synthetic customer'),approved_site);
 PERFORM shopping.issue_quote_with_estimate('a0000000-0000-4000-8000-000000000011',rid,1,1,'USD',5000,0,0,0,
  clock_timestamp()+interval '1 hour',clock_timestamp()+interval '1 day');
 PERFORM shopping.issue_quote_with_estimate('a0000000-0000-4000-8000-000000000011',rid,2,2,'USD',6000,0,0,0,
  clock_timestamp()+interval '1 hour',clock_timestamp()+interval '1 day');
 PERFORM shopping.accept_quote('a0000000-0000-4000-8000-000000000012',rid,3,2);
 UPDATE shopping.requests SET accepted_quote_revision=1 WHERE id=rid;
 UPDATE shopping.quotes SET accepted_at=clock_timestamp() WHERE request_id=rid AND revision=1;
END;
$$;
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE rid bigint;
BEGIN
 SELECT id INTO rid FROM shopping.customer_request_with_destination_by_key('a0000000-0000-4000-8000-000000000012',
  'b0000000-0000-4000-8000-000000000013');
 BEGIN
  PERFORM shopping.begin_purchase('a0000000-0000-4000-8000-000000000011',rid,4,gen_random_uuid());
  RAISE EXCEPTION 'superseded historical quote authorized purchase';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL;
 END;
END;
$$;
RESET ROLE;
ROLLBACK;
