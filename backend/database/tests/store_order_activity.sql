\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (89991),(89992),(89993);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89991000-0000-4000-8000-000000000001',89991),
 ('89992000-0000-4000-8000-000000000001',89992),
 ('89993000-0000-4000-8000-000000000001',89993);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (89991,89991,'active'),(89992,89992,'active');
DO $$
DECLARE
 owner_id uuid:='89991000-0000-4000-8000-000000000001';
 other_id uuid:='89992000-0000-4000-8000-000000000001';
 target bigint; other_store bigint; activity jsonb;
BEGIN
 target:=merchants.create_draft(owner_id,'89991000-0000-4000-8000-000000000002','متجر النشاط');
 other_store:=merchants.create_draft(other_id,'89992000-0000-4000-8000-000000000002','متجر آخر');
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,created_at) VALUES
 (899910001,'89991000-0000-4000-8000-000000000011',89993,target,'pending','YER',10,statement_timestamp()-interval '1 day'),
 (899910002,'89991000-0000-4000-8000-000000000012',89993,target,'completed','YER',10,statement_timestamp()-interval '167 hours'),
 (899910003,'89991000-0000-4000-8000-000000000013',89993,target,'accepted','YER',10,statement_timestamp()-interval '169 hours'),
 (899910004,'89991000-0000-4000-8000-000000000014',89993,other_store,'ready','YER',10,statement_timestamp()-interval '1 day');
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 activity:=commerce.store_order_activity(owner_id,target);
 ASSERT activity->>'storeId'=target::text;
 ASSERT activity->'counts'='{"pending":1,"accepted":0,"ready":0,"completed":1,"cancelled":0,"rejected":0}'::jsonb;
 ASSERT commerce.store_order_activity(other_id,target) IS NULL;
 ASSERT commerce.store_order_activity(owner_id,other_store) IS NULL;
 ASSERT commerce.store_order_activity('89993000-0000-4000-8000-000000000001',target) IS NULL;
 ASSERT commerce.store_order_activity(other_id,other_store)->'counts'->>'ready'='1';
 IF current_setting('bthwani.test_pending_orders',true)='on' THEN
   ASSERT commerce.store_order_page_ids(owner_id,target,'pending',NULL)=ARRAY[899910001]::bigint[];
   ASSERT commerce.store_order_page_ids(owner_id,target,'pending',899910001)='{}'::bigint[];
   ASSERT commerce.store_order_page_ids(other_id,target,'pending',NULL)='{}'::bigint[];
   ASSERT commerce.store_order_page_ids(owner_id,other_store,'pending',NULL)='{}'::bigint[];
 END IF;
END;
$$;
ROLLBACK;
