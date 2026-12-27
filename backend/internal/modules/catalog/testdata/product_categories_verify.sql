-- Exercise the Operator category lifecycle in the disposable verification database.
INSERT INTO identity.people(id) VALUES (903001);
INSERT INTO identity.identity_links(provider_subject,person_id)
VALUES ('00000000-0000-4000-8000-000000903001',903001);
INSERT INTO operators.operators(id,person_id,state) VALUES (903001,903001,'active');

DO $$
DECLARE
 actor uuid := '00000000-0000-4000-8000-000000903001';
 request_key uuid := '00000000-0000-4000-8000-000000903002';
 payload jsonb := '{"nameAr":"تصنيف تجريبي","nameEn":"Synthetic category","aliases":["Synthetic alias"],"active":true,"parentId":null,"sortOrder":10,"icon":"grid"}';
 created jsonb; child jsonb; updated jsonb; child_payload jsonb;
BEGIN
 IF catalog.manage_product_category('00000000-0000-4000-8000-000000903099','create',0,request_key,NULL,payload) IS NOT NULL
 THEN RAISE EXCEPTION 'Unauthorized category creation was allowed'; END IF;
 created := catalog.manage_product_category(actor,'create',0,request_key,NULL,payload);
 IF jsonb_typeof(created) IS DISTINCT FROM 'object' OR created->>'revision' IS DISTINCT FROM '1'
 THEN RAISE EXCEPTION 'Category creation failed: %',created; END IF;
 IF catalog.manage_product_category(actor,'create',0,request_key,NULL,payload) IS DISTINCT FROM created
 THEN RAISE EXCEPTION 'Category creation retry changed the receipt'; END IF;
 IF catalog.manage_product_category(actor,'create',0,'00000000-0000-4000-8000-000000903003',NULL,payload) <> '409'::jsonb
 THEN RAISE EXCEPTION 'Duplicate category was accepted'; END IF;
 child_payload := payload || jsonb_build_object('nameAr','فرع تجريبي','nameEn','Synthetic child',
  'aliases','[]'::jsonb,'parentId',created->'id');
 child := catalog.manage_product_category(actor,'create',0,'00000000-0000-4000-8000-000000903004',NULL,child_payload);
 IF jsonb_typeof(child) IS DISTINCT FROM 'object' OR child->>'parentId' IS DISTINCT FROM created->>'id'
 THEN RAISE EXCEPTION 'Child category creation failed: %',child; END IF;
 IF catalog.manage_product_category(actor,'update',(created->>'id')::bigint,NULL,1,
   payload || '{"active":false}'::jsonb) <> '409'::jsonb
 THEN RAISE EXCEPTION 'Parent with active child was deactivated'; END IF;
 updated := catalog.manage_product_category(actor,'update',(child->>'id')::bigint,NULL,1,
   child_payload || '{"active":false}'::jsonb);
 IF updated->>'active' IS DISTINCT FROM 'false' OR updated->>'revision' IS DISTINCT FROM '2'
 THEN RAISE EXCEPTION 'Child category retirement failed: %',updated; END IF;
 IF catalog.manage_product_category(actor,'update',(child->>'id')::bigint,NULL,1,child_payload) <> '409'::jsonb
 THEN RAISE EXCEPTION 'Stale category revision was accepted'; END IF;
 IF jsonb_array_length(catalog.public_product_categories(0)) <> 1
 THEN RAISE EXCEPTION 'Public categories did not reflect Operator changes'; END IF;
 IF (SELECT count(*) FROM catalog.product_category_events) <> 3
 THEN RAISE EXCEPTION 'Category audit events were not recorded'; END IF;
END $$;
