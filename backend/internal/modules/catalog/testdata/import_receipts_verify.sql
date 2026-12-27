-- Run after the isolated checkout fixture has installed the synthetic store.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.identity_links(provider_subject,person_id)
VALUES ('00000000-0000-4000-8000-000000902002',902002);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (902002,902002);
INSERT INTO catalog.product_categories(id,name_ar,name_en,aliases) OVERRIDING SYSTEM VALUE
VALUES (902002,'تصنيف الاستيراد التجريبي','Synthetic import category','{}');
INSERT INTO catalog.shared_products(id,title,category_id) OVERRIDING SYSTEM VALUE
VALUES (902002,'Synthetic import product',902002);
INSERT INTO catalog.shared_variants(id,product_id,label) OVERRIDING SYSTEM VALUE
VALUES (902002,902002,'Unit');
SET LOCAL session_replication_role=origin;
DO $$
DECLARE subject uuid:='00000000-0000-4000-8000-000000902002';
 job_id uuid:='00000000-0000-4000-8000-000000902020';
 commands jsonb; created jsonb; advanced jsonb; replay jsonb; closed jsonb; latest jsonb;
 item bigint; original_revision text; update_id uuid:='00000000-0000-4000-8000-000000902022';
BEGIN
 commands:=jsonb_build_array(jsonb_build_object('title','Synthetic import product',
  'input',jsonb_build_object('requestId','00000000-0000-4000-8000-000000902021',
   'variantId',902002,'unit','unit','priceMinor',100,'currency','USD','stockQty',5,'available',true)));
 created:=catalog.offer_import_job(subject,902002,'create',job_id,commands,NULL);
 IF created->>'next' IS DISTINCT FROM '0' OR created->'receipts' IS DISTINCT FROM '[]'::jsonb
 THEN RAISE EXCEPTION 'Import creation failed: %',created; END IF;
 advanced:=catalog.offer_import_job(subject,902002,'advance',job_id,NULL,0);
 IF advanced->>'next' IS DISTINCT FROM '1' OR jsonb_array_length(advanced->'receipts')<>1
  OR advanced#>>'{receipts,0,index}' IS DISTINCT FROM '0'
  OR NOT EXISTS(SELECT FROM catalog.store_items WHERE id=(advanced#>>'{receipts,0,itemId}')::bigint
   AND request_id='00000000-0000-4000-8000-000000902021'
   AND revision::text=advanced#>>'{receipts,0,revision}')
 THEN RAISE EXCEPTION 'Import receipt missing: %',advanced; END IF;
 replay:=catalog.offer_import_job(subject,902002,'advance',job_id,NULL,0);
 IF replay IS DISTINCT FROM advanced THEN RAISE EXCEPTION 'Import replay changed receipt'; END IF;
 closed:=catalog.offer_import_job(subject,902002,'close',job_id,NULL,1);
 latest:=catalog.offer_import_job(subject,902002,'read',NULL,NULL,NULL)->0;
 IF closed->>'closed' IS DISTINCT FROM 'true' OR latest IS DISTINCT FROM closed
  OR closed->'receipts' IS DISTINCT FROM advanced->'receipts'
 THEN RAISE EXCEPTION 'Closed import receipt could not be recovered: %',latest; END IF;
 item:=(advanced#>>'{receipts,0,itemId}')::bigint;
 original_revision:=advanced#>>'{receipts,0,revision}';
 commands:=jsonb_build_array(jsonb_build_object('title','Synthetic import product',
  'input',jsonb_build_object('requestId','00000000-0000-4000-8000-000000902023',
   'variantId',902002,'unit','unit','priceMinor',110,'currency','USD','stockQty',5,'available',true),
  'update',jsonb_build_object('itemId',item,'title','Synthetic import product · Unit','revision',original_revision)));
 created:=catalog.offer_import_job(subject,902002,'create',update_id,commands,NULL);
 IF created->>'next' IS DISTINCT FROM '0' THEN RAISE EXCEPTION 'Update batch failed: %',created; END IF;
 advanced:=catalog.offer_import_job(subject,902002,'advance',update_id,NULL,0);
 IF advanced#>>'{receipts,0,itemId}' IS DISTINCT FROM item::text
  OR (advanced#>>'{receipts,0,revision}')::bigint<=original_revision::bigint
 THEN RAISE EXCEPTION 'Update receipt failed: %',advanced; END IF;
 replay:=catalog.offer_import_job(subject,902002,'close',job_id,NULL,1);
 IF replay IS DISTINCT FROM closed THEN RAISE EXCEPTION 'Original receipt changed after update'; END IF;
 IF catalog.offer_import_job('00000000-0000-4000-8000-000000902001',902002,'read',NULL,NULL,NULL) IS NOT NULL
 THEN RAISE EXCEPTION 'Import receipt exposed to another person'; END IF;
END $$;
ROLLBACK;
