-- Verify immutable customer destinations, private projections and legacy recovery.
BEGIN;
-- Synthetic approved site for this isolated fixture.
INSERT INTO shopping.sites(name,domain,active) VALUES ('Synthetic site','shopping.example',true) ON CONFLICT(domain) DO NOTHING;
INSERT INTO identity.people(id) VALUES (992931),(992932),(992933);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('a0000000-0000-4000-8000-000000000031',992931),
 ('a0000000-0000-4000-8000-000000000032',992932),
 ('a0000000-0000-4000-8000-000000000033',992933);
INSERT INTO operators.operators(id,person_id,state) VALUES (992931,992931,'active');
INSERT INTO shopping.grants(person_id,capability) VALUES (992931,'sourcing_manage');
INSERT INTO geography.cities(id,country_code,name,created_by) VALUES (992930,'YE','Destination city',992931);
INSERT INTO geography.service_areas(id,city_id,name,created_by) VALUES (992930,992930,'Destination area',992931);
INSERT INTO geography.customer_addresses(id,person_id,label,service_area_id,address,recipient_name,latitude,longitude)
 VALUES (992930,992932,'Home',992930,'Original street','Original name',15.2,44.1),
        (992931,992933,'Other',992930,'Private street','Other name',NULL,NULL);
-- An unbound historical request with a previously accepted quote.
INSERT INTO shopping.requests(customer_person_id,creation_key,product_url,quantity,state,accepted_quote_revision,revision)
 VALUES (992932,'b0000000-0000-4000-8000-000000000031','https://example.com/legacy',1,'accepted',1,3);
INSERT INTO shopping.quotes(request_id,revision,currency,product_minor,expires_at,estimated_delivery_at,accepted_at,created_by)
 SELECT id,1,'USD',100,now()+interval '1 hour',now()+interval '1 day',now(),992931
 FROM shopping.requests WHERE creation_key='b0000000-0000-4000-8000-000000000031';
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
 approved_site bigint := (SELECT (value->>'id')::bigint FROM jsonb_array_elements(shopping.list_sites(NULL,false)) WHERE value->>'domain'='shopping.example');
 op uuid := 'a0000000-0000-4000-8000-000000000031';
 customer uuid := 'a0000000-0000-4000-8000-000000000032';
 other uuid := 'a0000000-0000-4000-8000-000000000033';
 key uuid := 'b0000000-0000-4000-8000-000000000032';
 legacy_key uuid := 'b0000000-0000-4000-8000-000000000031';
 selected jsonb := '{"kind":"saved","addressId":992930,"addressRevision":"1"}';
 manual jsonb := '{"kind":"manual","serviceAreaId":992930,"address":"Manual street","recipientName":"Name","latitude":0,"longitude":-180}';
 rid bigint;
 legacy bigint;
BEGIN
 IF has_function_privilege(current_user,'shopping.create_request_once(uuid,uuid,text,text,bigint)','EXECUTE')
  OR has_table_privilege(current_user,'shopping.delivery_destinations','SELECT') THEN
  RAISE EXCEPTION 'legacy or direct destination access is available';
 END IF;
 BEGIN
  PERFORM * FROM shopping.create_request_for_site(customer,gen_random_uuid(),'https://other.shopping.example/item','',1,selected,approved_site);
  RAISE EXCEPTION 'unpublished subdomain accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 BEGIN
  PERFORM * FROM shopping.create_request_for_site(customer,key,'https://shopping.example/item','',1,
   '{"kind":"saved","addressId":992931,"addressRevision":"1"}',approved_site);
  RAISE EXCEPTION 'foreign address accepted';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL;
 END;
 BEGIN
  PERFORM * FROM shopping.create_request_for_site(customer,key,'https://shopping.example/item','',1,
   '{"kind":"manual","serviceAreaId":992930,"address":"Street","recipientName":"Name","latitude":0}',approved_site);
  RAISE EXCEPTION 'unpaired coordinates accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 SELECT id INTO rid FROM shopping.create_request_for_site(customer,key,'https://www.shopping.example/item','',1,selected,approved_site);
 IF NOT EXISTS (SELECT FROM shopping.customer_request_with_destination_by_key(customer,key)
  WHERE destination->>'address'='Original street' AND destination->>'latitude'='15.2') THEN
  RAISE EXCEPTION 'customer snapshot missing';
 END IF;
 IF EXISTS (SELECT FROM shopping.customer_request_with_destination_by_key(other,key)) THEN
  RAISE EXCEPTION 'foreign customer read snapshot';
 END IF;
 IF NOT EXISTS (SELECT FROM shopping.list_operator_requests(op,NULL)
  WHERE id=rid AND destination->>'serviceAreaId'='992930' AND NOT (destination ?| ARRAY['address','recipientName','latitude','longitude'])) THEN
  RAISE EXCEPTION 'operator destination projection leaked or missing';
 END IF;
 SELECT id INTO legacy FROM shopping.customer_request_with_destination_by_key(customer,legacy_key);
 BEGIN
  PERFORM shopping.begin_purchase(op,legacy,3,gen_random_uuid());
  RAISE EXCEPTION 'unbound historical consent authorized purchase';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL;
 END;
 BEGIN
  PERFORM shopping.attach_destination(other,legacy,3,manual);
  RAISE EXCEPTION 'foreign attachment accepted';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL;
 END;
 IF shopping.attach_destination(customer,legacy,3,manual)<>4 OR shopping.attach_destination(customer,legacy,3,manual)<>4 THEN
  RAISE EXCEPTION 'attachment replay failed';
 END IF;
 BEGIN
  PERFORM shopping.accept_quote(customer,legacy,4,1);
  RAISE EXCEPTION 'historical quote accepted after attachment';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL;
 END;
 PERFORM shopping.issue_quote_with_estimate(op,legacy,4,2,'USD',200,0,0,0,now()+interval '1 hour',now()+interval '1 day');
 PERFORM shopping.accept_quote(customer,legacy,5,2);
END;
$$;
RESET ROLE;
UPDATE geography.customer_addresses SET address='Changed street',revision=2 WHERE id=992930;
DELETE FROM geography.customer_addresses WHERE id=992930;
UPDATE geography.service_areas SET active=false WHERE id=992930;
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
 approved_site bigint := (SELECT (value->>'id')::bigint FROM jsonb_array_elements(shopping.list_sites(NULL,false)) WHERE value->>'domain'='shopping.example');
 customer uuid := 'a0000000-0000-4000-8000-000000000032';
 op uuid := 'a0000000-0000-4000-8000-000000000031';
 key uuid := 'b0000000-0000-4000-8000-000000000032';
 selected jsonb := '{"kind":"saved","addressId":992930,"addressRevision":"1"}';
 rid bigint;
BEGIN
 SELECT id INTO rid FROM shopping.create_request_for_site(customer,key,'https://www.shopping.example/item','',1,selected,approved_site);
 IF NOT EXISTS (SELECT FROM shopping.customer_request_with_destination_by_key(customer,key)
  WHERE destination->>'address'='Original street') THEN RAISE EXCEPTION 'deleted address changed snapshot'; END IF;
 BEGIN
  PERFORM * FROM shopping.create_request_for_site(customer,gen_random_uuid(),'https://shopping.example/item','',1,selected,approved_site);
  RAISE EXCEPTION 'deleted saved address accepted';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL;
 END;
 BEGIN
  PERFORM shopping.issue_quote_with_estimate(op,rid,1,1,'USD',100,0,0,0,now()+interval '1 hour',now()+interval '1 day');
  RAISE EXCEPTION 'inactive service area accepted';
 EXCEPTION WHEN SQLSTATE 'PT409' THEN NULL;
 END;
END;
$$;
RESET ROLE;
ROLLBACK;
