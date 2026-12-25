\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (99601),(99602),(99603);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('99601000-0000-4000-8000-000000000001',99601),
 ('99602000-0000-4000-8000-000000000001',99602),
 ('99603000-0000-4000-8000-000000000001',99603);
INSERT INTO operators.operators(id,person_id,state) VALUES (99603,99603,'active');
DO $$
DECLARE
 customer uuid:='99601000-0000-4000-8000-000000000001';
 other uuid:='99602000-0000-4000-8000-000000000001';
 op uuid:='99603000-0000-4000-8000-000000000001';
 request_key uuid:=gen_random_uuid();
 upload_key uuid:=gen_random_uuid();
 quote_key uuid:=gen_random_uuid();
 expiry timestamptz:=clock_timestamp()+interval '1 hour';
 pdf bytea:=convert_to('%PDF-1.7 synthetic %%EOF','UTF8');
 p jsonb; r jsonb; q jsonb; id_value bigint; doc_id bigint; rev bigint; quote_from bigint; cancel_id bigint;
 first_page jsonb; next_page jsonb; rate_id bigint; other_rate_id bigint; last_upload uuid;
BEGIN
 ASSERT NOT has_table_privilege('scope_runtime','logistics.service_documents','SELECT,INSERT,UPDATE,DELETE'),
  'runtime cannot read private document tables';
 ASSERT NOT has_function_privilege('scope_runtime','logistics.service_operator(uuid)','EXECUTE'),
  'runtime cannot invoke internal authorization helper';
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 ASSERT logistics.list_service_policies(customer,false,NULL)='{"items":[],"more":false}'::jsonb,'no service activated by default';
 ASSERT logistics.list_service_policies(customer,true,NULL) IS NULL,'customer cannot read operator policy workspace';
 ASSERT logistics.save_service_policy(customer,'test_service',0,'خدمة اختبار',true,true,ARRAY['permit'],'شروط عرض اختبار','شروط إلغاء اختبار') IS NULL,
  'customer cannot configure a policy';
 BEGIN
  PERFORM logistics.save_service_policy(op,'test_service',0,chr(65533),true,false,ARRAY[]::text[],'عرض','إلغاء');
  ASSERT false,'replacement character cannot poison a policy';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
  PERFORM logistics.create_service_request(customer,gen_random_uuid(),'test_service',1,chr(65533),NULL,NULL,NULL,NULL,NULL,NULL);
  ASSERT false,'replacement character cannot poison a request';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 p:=logistics.save_service_policy(op,'test_service',0,'خدمة اختبار',true,true,ARRAY['permit'],'شروط عرض اختبار','شروط إلغاء اختبار');
 ASSERT (p->>'revision')::bigint=1,'operator creates a synthetic policy';
 ASSERT logistics.save_service_policy(op,'test_service',0,'خدمة اختبار',true,true,ARRAY['permit'],'شروط عرض اختبار','شروط إلغاء اختبار')=p,
  'identical policy retry returns original revision';
 BEGIN
  PERFORM logistics.create_service_request(customer,request_key,'test_service',1,'وصف',NULL,NULL,NULL,NULL,NULL,NULL);
  ASSERT false,'locations required by policy';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
  PERFORM logistics.create_service_request(customer,request_key,'test_service',1,'وصف','نقطة أ',15,NULL,'نقطة ب',16,45);
  ASSERT false,'partial location rejected';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 r:=logistics.create_service_request(customer,request_key,'test_service',1,'وصف','نقطة أ',15,44,'نقطة ب',16,45);
 id_value:=(r->>'id')::bigint;
 ASSERT r->>'status'='requested' AND (r->>'revision')::bigint=1,'request created';
 ASSERT logistics.create_service_request(customer,request_key,'test_service',1,'وصف','نقطة أ',15,44,'نقطة ب',16,45)=r,
  'original request replays';
 ASSERT logistics.service_request_for_customer_key(customer,request_key)=r,'owner recovers creation by key';
 ASSERT logistics.service_request_for_customer_key(other,request_key) IS NULL,'other customer cannot recover request';
 ASSERT logistics.service_request_for_customer_key(op,request_key) IS NULL,'operator cannot recover through customer lookup';
 ASSERT logistics.service_request_for_customer_key(customer,gen_random_uuid()) IS NULL,'unknown key returns no request';
 BEGIN
  PERFORM logistics.service_request_for_customer_key(customer,'00000000-0000-0000-0000-000000000000');
  ASSERT false,'nil lookup key rejected';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
  PERFORM logistics.create_service_request(customer,request_key,'test_service',1,'تغيير','نقطة أ',15,44,'نقطة ب',16,45);
  ASSERT false,'changed request cannot reuse key';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 ASSERT logistics.service_request_for_actor(other,id_value,false) IS NULL,'other customer cannot read';
 ASSERT logistics.service_request_for_actor(customer,id_value,true) IS NULL,'customer cannot read operator view';
 ASSERT logistics.quote_service_request(customer,id_value,1,quote_key,100,'YER','نطاق',expiry) IS NULL,
  'customer cannot issue quotes';
 BEGIN
  PERFORM logistics.quote_service_request(op,id_value,1,quote_key,100,'YER','نطاق',expiry);
  ASSERT false,'missing required documents prevent quotes';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 ASSERT logistics.upload_service_document(other,id_value,1,upload_key,'permit',pdf) IS NULL,'other customer cannot upload';
 BEGIN
  PERFORM logistics.upload_service_document(customer,id_value,1,upload_key,'permit',convert_to('invalid file','UTF8'));
  ASSERT false,'invalid document rejected';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 r:=logistics.upload_service_document(customer,id_value,1,upload_key,'permit',pdf);
 doc_id:=(r->'documents'->0->>'id')::bigint; rev:=(r->>'revision')::bigint;
 ASSERT rev=2 AND doc_id>0,'document metadata stored';
 ASSERT logistics.upload_service_document(customer,id_value,1,upload_key,'permit',pdf)=r,'document replay is safe';
 ASSERT logistics.read_service_document(other,id_value,doc_id,false) IS NULL,'private document denied to other customer';
 ASSERT logistics.read_service_document(op,id_value,doc_id,false) IS NULL,'customer route cannot use Operator privileges';
 ASSERT logistics.read_service_document(customer,id_value,doc_id,true) IS NULL,'customer cannot use Operator view';
 ASSERT logistics.read_service_document(customer,id_value,doc_id,false)=pdf AND logistics.read_service_document(op,id_value,doc_id,true)=pdf,
  'document readable only by owner and active operator';
 q:=logistics.quote_service_request(op,id_value,rev,gen_random_uuid(),90,'YER','عرض قصير',clock_timestamp()+interval '1 second');
 rev:=(q->>'revision')::bigint;
 PERFORM pg_sleep(1.1);
 BEGIN
  PERFORM logistics.accept_service_quote(customer,id_value,rev);
  ASSERT false,'expired quote cannot be accepted';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 quote_from:=rev;
 q:=logistics.quote_service_request(op,id_value,rev,quote_key,100,'YER','نطاق',expiry);
 rev:=(q->>'revision')::bigint;
 ASSERT q->>'status'='quoted' AND (q->'quote'->>'amountMinor')::bigint=100,'quote records explicit terms';
 ASSERT logistics.quote_service_request(op,id_value,quote_from,quote_key,100,'YER','نطاق',expiry)=q,'quote replay is safe';
 ASSERT logistics.accept_service_quote(other,id_value,rev) IS NULL,'other customer cannot accept';
 q:=logistics.quote_service_request(op,id_value,rev,gen_random_uuid(),120,'YER','نطاق محدث',expiry);
 BEGIN
  PERFORM logistics.accept_service_quote(customer,id_value,rev);
  ASSERT false,'superseded quote cannot be accepted';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 rev:=(q->>'revision')::bigint;
 q:=logistics.accept_service_quote(customer,id_value,rev);
 ASSERT q->>'status'='accepted' AND (q->>'acceptedQuoteRevision')::bigint=rev,'acceptance binds exact quote';
 ASSERT logistics.accept_service_quote(customer,id_value,rev)=q,'acceptance replay is safe';
 r:=logistics.create_service_request(customer,gen_random_uuid(),'test_service',1,'طلب ملغى','نقطة أ',15,44,'نقطة ب',16,45);
 cancel_id:=(r->>'id')::bigint;
 r:=logistics.cancel_service_request(customer,cancel_id,1);
 ASSERT r->>'status'='cancelled' AND logistics.cancel_service_request(customer,cancel_id,1)=r,
  'unaccepted requests can be cancelled and replayed';
 BEGIN
  PERFORM logistics.cancel_service_request(customer,id_value,(q->>'revision')::bigint);
  ASSERT false,'accepted commitments cannot be cancelled by unapproved rules';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 p:=logistics.save_service_policy(op,'test_service',1,'خدمة اختبار',false,true,ARRAY['permit'],'شروط عرض اختبار','شروط إلغاء اختبار');
 ASSERT (p->>'revision')::bigint=2,'policy revision preserved';
 ASSERT logistics.create_service_request(customer,request_key,'test_service',1,'وصف','نقطة أ',15,44,'نقطة ب',16,45)->>'status'='accepted',
  'historical request replay survives policy deactivation';
 BEGIN
  PERFORM logistics.create_service_request(customer,gen_random_uuid(),'test_service',1,'وصف','نقطة أ',15,44,'نقطة ب',16,45);
  ASSERT false,'inactive policy cannot create new requests';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 ASSERT jsonb_array_length(logistics.list_service_requests(other,false,NULL)->'items')=0,'customer list is scoped';
 ASSERT jsonb_array_length(logistics.list_service_requests(op,true,NULL)->'items')=2,'operator reads authorized work';

 -- Latest policy revisions are selected before filtering and pagination.
 FOR i IN 1..52 LOOP
  PERFORM logistics.save_service_policy(op,'page_'||lpad(i::text,2,'0'),0,'خدمة',true,false,ARRAY[]::text[],'عرض','إلغاء');
 END LOOP;
 PERFORM logistics.save_service_policy(op,'page_10',1,'خدمة',false,false,ARRAY[]::text[],'عرض','إلغاء');
 first_page:=logistics.list_service_policies(customer,false,NULL);
 ASSERT (first_page->>'more')::boolean AND jsonb_array_length(first_page->'items')=50,
  'customer policy page is bounded';
 ASSERT first_page->'items'->49->>'code'='page_51','inactive latest revision is filtered before pagination';
 next_page:=logistics.list_service_policies(customer,false,'page_51');
 ASSERT NOT (next_page->>'more')::boolean AND jsonb_array_length(next_page->'items')=1
  AND next_page->'items'->0->>'code'='page_52','customer policy cursor returns remaining active code';
 first_page:=logistics.list_service_policies(op,true,NULL);
 ASSERT (first_page->>'more')::boolean AND first_page->'items'->49->>'code'='page_50',
  'operator policy page includes inactive latest revision';
 next_page:=logistics.list_service_policies(op,true,'page_50');
 ASSERT jsonb_array_length(next_page->'items')=3 AND next_page->'items'->2->>'code'='test_service',
  'operator cursor includes inactive policies';
 BEGIN
  PERFORM logistics.list_service_policies(customer,false,'BAD');
  ASSERT false,'invalid policy cursor rejected';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;

 -- Every new upload is counted across the customer's requests. Replays remain
 -- safe at both limits and changed content cannot reuse the key.
 PERFORM logistics.save_service_policy(op,'rate_service',0,'خدمة',true,false,ARRAY['permit'],'عرض','إلغاء');
 r:=logistics.create_service_request(other,gen_random_uuid(),'rate_service',1,'طلب',NULL,NULL,NULL,NULL,NULL,NULL);
 rate_id:=(r->>'id')::bigint;
 r:=logistics.create_service_request(other,gen_random_uuid(),'rate_service',1,'طلب آخر',NULL,NULL,NULL,NULL,NULL,NULL);
 other_rate_id:=(r->>'id')::bigint;
 FOR i IN 1..32 LOOP
  last_upload:=gen_random_uuid();
  r:=logistics.upload_service_document(other,rate_id,i,last_upload,'permit',pdf);
 END LOOP;
 ASSERT (r->>'revision')::bigint=33,'32 uploads recorded';
 ASSERT logistics.upload_service_document(other,rate_id,32,last_upload,'permit',pdf)=r,
  'identical replay succeeds at both limits';
 BEGIN
  PERFORM logistics.upload_service_document(other,rate_id,32,last_upload,'permit',convert_to('%PDF-1.7 changed %%EOF','UTF8'));
  ASSERT false,'changed replay rejected at limit';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 BEGIN
  PERFORM logistics.upload_service_document(other,rate_id,33,gen_random_uuid(),'permit',pdf);
  ASSERT false,'per-request upload limit enforced';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 BEGIN
  PERFORM logistics.upload_service_document(other,other_rate_id,1,gen_random_uuid(),'permit',pdf);
  ASSERT false,'customer hourly limit spans requests';
 EXCEPTION WHEN SQLSTATE 'P0429' THEN NULL; END;
 r:=logistics.create_service_request(customer,gen_random_uuid(),'rate_service',1,'طلب مستقل',NULL,NULL,NULL,NULL,NULL,NULL);
 ASSERT logistics.upload_service_document(customer,(r->>'id')::bigint,1,gen_random_uuid(),'permit',pdf)->>'status'='requested',
  'another customer has an independent upload budget';
 EXECUTE 'RESET ROLE';
END $$;
ROLLBACK;
