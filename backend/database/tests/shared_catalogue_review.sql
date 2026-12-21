\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (8971),(8972);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89710000-0000-4000-8000-000000000001',8971),('89720000-0000-4000-8000-000000000001',8972);
INSERT INTO operators.operators(id,person_id,state) VALUES (8971,8971,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (8972,8972,'active');
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE op uuid:='89710000-0000-4000-8000-000000000001';
 merchant uuid:='89720000-0000-4000-8000-000000000001';
 j jsonb; variant bigint; store bigint; item bigint;
BEGIN
 j:=catalog.save_shared_product(op,0,0,'حليب','علامة','لتر','{}','00000000000017');
 variant:=(j->>'variantId')::bigint;
 ASSERT variant>0;
 ASSERT catalog.review_shared_catalogue(merchant,'حليب','علامة','لتر','00000000000017',0) IS NULL;
 j:=catalog.review_shared_catalogue(op,'اسم آخر','','','00000000000017',0);
 ASSERT jsonb_array_length(j)=1 AND j->0->>'reason'='gtin' AND (j->0->'variant'->>'variantId')::bigint=variant;
 j:=catalog.review_shared_catalogue(op,'حليب','علامة','لتر','',0);
 ASSERT jsonb_array_length(j)=1 AND j->0->>'reason'='variant';
 j:=catalog.review_shared_catalogue(op,'حليب','علامة','نصف لتر','',0);
 ASSERT jsonb_array_length(j)=1 AND j->0->>'reason'='product';
 ASSERT catalog.review_shared_catalogue(op,'حليب','علامة','لتر','00000000000017',variant)='[]'::jsonb;
 ASSERT catalog.review_shared_catalogue(op,'حليب','','','123',0)='400'::jsonb;
 store:=merchants.create_draft(merchant,'89720000-0000-4000-8000-000000000002','متجر خاص');
 item:=catalog.create_item(merchant,store,'89720000-0000-4000-8000-000000000003','منتج خاص','قطعة',100,'YER',1,true);
 ASSERT item>0;
 ASSERT catalog.review_shared_catalogue(op,'منتج خاص','','','',0)='[]'::jsonb;
END;
$$;
ROLLBACK;
