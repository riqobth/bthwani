-- Exercise the application role and the quote boundary without privileged reads.
BEGIN;
-- Synthetic approved site for this isolated fixture.
INSERT INTO shopping.sites(name,domain,active) VALUES ('Synthetic site','shopping.example',true) ON CONFLICT(domain) DO NOTHING;
INSERT INTO identity.people(id) VALUES (992901),(992902),(992903);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('a0000000-0000-4000-8000-000000000001',992901),
 ('a0000000-0000-4000-8000-000000000002',992902),
 ('a0000000-0000-4000-8000-000000000003',992903);
INSERT INTO operators.operators(id,person_id,state) VALUES (992901,992901,'active');
INSERT INTO shopping.grants(person_id,capability) VALUES (992901,'sourcing_manage');
INSERT INTO developer.grants(person_id,capability) VALUES (992901,'credentials_manage');
INSERT INTO developer.scope_grants(person_id,capability,owner_scope) VALUES (992901,'credentials_manage','tenant-a');
INSERT INTO geography.cities(id,country_code,name,created_by) VALUES (992910,'YE','Synthetic 992910',992901);
INSERT INTO geography.service_areas(id,city_id,name,created_by) VALUES (992910,992910,'Synthetic area 992910',992901);
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
 approved_site bigint := (SELECT (value->>'id')::bigint FROM jsonb_array_elements(shopping.list_sites(NULL,false)) WHERE value->>'domain'='shopping.example');
 op uuid := 'a0000000-0000-4000-8000-000000000001';
 customer uuid := 'a0000000-0000-4000-8000-000000000002';
 other_customer uuid := 'a0000000-0000-4000-8000-000000000003';
 creation_key uuid := 'b0000000-0000-4000-8000-000000000001';
 request_id bigint;
 replay_id bigint;
BEGIN
 IF has_function_privilege(current_user,'shopping.create_request_with_destination(uuid,uuid,text,text,bigint,jsonb)','EXECUTE') THEN
  RAISE EXCEPTION 'site-free creation is available to runtime';
 END IF;
 BEGIN
  PERFORM * FROM shopping.create_request_with_destination(customer,creation_key,'https://example.com/item','blue',1,
   jsonb_build_object('kind','manual','serviceAreaId',992910,'address','Synthetic street','recipientName','Synthetic customer'));
  RAISE EXCEPTION 'site-free creation succeeded';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 BEGIN
  PERFORM * FROM shopping.create_request_for_site(customer,creation_key,'https://example.com/item','blue',1,
   jsonb_build_object('kind','manual','serviceAreaId',992910,'address','Synthetic street','recipientName','Synthetic customer'),approved_site);
  RAISE EXCEPTION 'unapproved domain succeeded';
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 IF to_regprocedure('shopping.assign_local_group(uuid,bigint,bigint,text,bigint)') IS NOT NULL THEN
  RAISE EXCEPTION 'legacy assignment bypass is available';
 END IF;
 PERFORM * FROM developer.list_credentials(op,NULL);
 BEGIN
  PERFORM * FROM developer.list_credentials(other_customer,NULL);
  RAISE EXCEPTION 'ungranted developer read succeeded';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 BEGIN
  PERFORM 1 FROM developer.api_credentials;
  RAISE EXCEPTION 'direct table access succeeded';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 PERFORM developer.create_credential(op,'tenant-a','btw_abcdef12',repeat('a',64),ARRAY['orders:read'],NULL);
 BEGIN
  PERFORM developer.create_credential(op,'tenant-b','btw_abcdef13',repeat('b',64),ARRAY['orders:read'],NULL);
  RAISE EXCEPTION 'foreign credential created';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 SELECT id INTO request_id FROM shopping.create_request_for_site(customer,creation_key,'https://shopping.example/item','blue',1,jsonb_build_object('kind','manual','serviceAreaId',992910,'address','Synthetic street','recipientName','Synthetic customer'),approved_site);
 SELECT id INTO replay_id FROM shopping.create_request_for_site(customer,creation_key,'https://shopping.example/item','blue',1,jsonb_build_object('kind','manual','serviceAreaId',992910,'address','Synthetic street','recipientName','Synthetic customer'),approved_site);
 IF request_id <> replay_id THEN RAISE EXCEPTION 'request replay duplicated'; END IF;
 IF NOT EXISTS (SELECT FROM shopping.customer_request_with_destination_by_key(customer,creation_key) WHERE id=request_id)
   OR EXISTS (SELECT FROM shopping.customer_request_with_destination_by_key(other_customer,creation_key)) THEN
  RAISE EXCEPTION 'request key readback crossed customer boundary';
 END IF;
 BEGIN
  PERFORM * FROM shopping.create_request_for_site(customer,creation_key,'https://shopping.example/item','red',1,jsonb_build_object('kind','manual','serviceAreaId',992910,'address','Synthetic street','recipientName','Synthetic customer'),approved_site);
  RAISE EXCEPTION 'changed request replay succeeded';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL;
 END;
 BEGIN
  PERFORM * FROM shopping.create_request_for_site(customer,'00000000-0000-0000-0000-000000000000','https://shopping.example/item','blue',1,jsonb_build_object('kind','manual','serviceAreaId',992910,'address','Synthetic street','recipientName','Synthetic customer'),approved_site);
  RAISE EXCEPTION 'empty request key succeeded';
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 BEGIN
  PERFORM shopping.create_request(customer,'https://shopping.example/item','blue',1);
  RAISE EXCEPTION 'legacy creation bypass succeeded';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 IF (SELECT count(*) FROM shopping.list_customer_requests_with_destination(other_customer,NULL)) <> 0 THEN
  RAISE EXCEPTION 'foreign customer read succeeded';
 END IF;
 BEGIN
  PERFORM * FROM shopping.list_operator_requests(other_customer,NULL);
  RAISE EXCEPTION 'ungranted operator read succeeded';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 IF NOT EXISTS (SELECT FROM shopping.list_operator_requests(op,NULL) WHERE id=request_id AND state='draft') THEN
  RAISE EXCEPTION 'authorized operator cannot review draft';
 END IF;
 PERFORM shopping.issue_quote_with_estimate(op,request_id,1,1,'USD',5000,0,0,0,
   clock_timestamp()+interval '1 hour',clock_timestamp()+interval '1 day');
 IF NOT EXISTS (SELECT FROM shopping.list_customer_requests_with_destination(customer,NULL)
     WHERE id=request_id AND quote->>'revision'='1' AND quote->>'productMinor'='5000'
       AND quote->>'estimatedDeliveryAt' IS NOT NULL) THEN
  RAISE EXCEPTION 'customer quote projection missing';
 END IF;
 IF NOT EXISTS (SELECT FROM shopping.create_request_for_site(customer,creation_key,'https://shopping.example/item','blue',1,jsonb_build_object('kind','manual','serviceAreaId',992910,'address','Synthetic street','recipientName','Synthetic customer'),approved_site)
                WHERE id=request_id AND state='quoted' AND revision=2) THEN
  RAISE EXCEPTION 'replay did not return current state';
 END IF;
 SELECT id INTO replay_id FROM shopping.create_request_for_site(other_customer,creation_key,'https://shopping.example/item','blue',1,jsonb_build_object('kind','manual','serviceAreaId',992910,'address','Synthetic street','recipientName','Synthetic customer'),approved_site);
 IF replay_id=request_id THEN RAISE EXCEPTION 'creation key escaped customer scope'; END IF;
 BEGIN
  PERFORM shopping.issue_quote_with_estimate(op,request_id,2,3,'USD',7000,0,0,0,
    clock_timestamp()+interval '1 hour',clock_timestamp()+interval '1 day');
  RAISE EXCEPTION 'skipped quote revision succeeded';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL;
 END;
 PERFORM shopping.issue_quote_with_estimate(op,request_id,2,2,'USD',7000,0,0,0,
   clock_timestamp()+interval '1 hour',clock_timestamp()+interval '1 day');
 BEGIN
  PERFORM shopping.accept_quote(customer,request_id,3,1);
  RAISE EXCEPTION 'replaced quote accepted';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL;
 END;
 BEGIN
  PERFORM shopping.accept_quote(other_customer,request_id,3,2);
  RAISE EXCEPTION 'foreign customer accepted';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL;
 END;
 IF shopping.accept_quote(customer,request_id,3,2) <> 4 THEN RAISE EXCEPTION 'wrong revision'; END IF;
 BEGIN
  PERFORM shopping.cancel_request(customer,request_id,3);
  RAISE EXCEPTION 'stale cancellation succeeded';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL;
 END;
END;
$$;
RESET ROLE;
ROLLBACK;
