-- The checkout fixture supplies Store 902002.
BEGIN;
INSERT INTO identity.people(id) VALUES (906001);
INSERT INTO identity.identity_links(provider_subject,person_id)
 VALUES ('00000000-0000-4000-8000-000000906002',902002),
        ('00000000-0000-4000-8000-000000906001',906001);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (902002,902002);
INSERT INTO operators.operators(id,person_id,state) VALUES (906001,906001,'active');
DO $$
DECLARE merchant uuid:='00000000-0000-4000-8000-000000906002';
 reviewer uuid:='00000000-0000-4000-8000-000000906001';
 category jsonb; product jsonb; receipt jsonb; result jsonb; fixed bigint; measured bigint; rev bigint;
BEGIN
 category:=catalog.manage_product_category(reviewer,'create',0,'00000000-0000-4000-8000-000000906003',NULL,
  '{"nameAr":"تصنيف مقارنة","nameEn":"","aliases":[],"active":true,"parentId":null,"sortOrder":0,"icon":"grid"}');
 product:=catalog.create_categorized_public_product(reviewer,'00000000-0000-4000-8000-000000906004',
  (category->>'id')::bigint,'منتج مقارنة','','قطعة','{"اللون":"أحمر","عضوي":true,"الوزن":2}','');
 receipt:=catalog.create_catalogue_offer(merchant,902002,(product->>'variantId')::bigint,
  '00000000-0000-4000-8000-000000906005','قطعة',123,'USD',5,true);
 fixed:=(receipt->>'itemId')::bigint;
 result:=catalog.public_offer_comparison(902002,fixed);
 IF result->'attributes' IS DISTINCT FROM '{"اللون":"أحمر","عضوي":true,"الوزن":2}'::jsonb
  OR result->>'priceMinor' IS DISTINCT FROM '123' OR result ? 'stockQty'
  OR catalog.public_offer_comparison(902003,fixed)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Invalid public fixed comparison: %',result; END IF;
 SELECT revision INTO STRICT rev FROM catalog.store_items WHERE id=fixed;
 PERFORM catalog.update_item(merchant,902002,fixed,rev,150,'USD',true);
 IF catalog.public_offer_comparison(902002,fixed)->>'priceMinor' IS DISTINCT FROM '150'
 THEN RAISE EXCEPTION 'Comparison price did not refresh'; END IF;
 product:=catalog.create_categorized_public_product(reviewer,'00000000-0000-4000-8000-000000906006',
  (category->>'id')::bigint,'منتج مقاس','','كغ','{"المنشأ":"محلي"}','');
 receipt:=catalog.create_variable_sale_offer(merchant,902002,(product->>'variantId')::bigint,
  '00000000-0000-4000-8000-000000906007','mass',200,'USD',10000,true);
 measured:=(receipt->>'itemId')::bigint;
 result:=catalog.public_offer_comparison(902002,measured);
 IF result->>'measurement' IS DISTINCT FROM 'mass' OR result->>'priceMinor' IS DISTINCT FROM '200'
  OR result->'attributes' IS DISTINCT FROM '{"المنشأ":"محلي"}'::jsonb OR result ? 'availableBase'
 THEN RAISE EXCEPTION 'Invalid measured comparison: %',result; END IF;
 SELECT revision INTO STRICT rev FROM catalog.store_items WHERE id=fixed;
 PERFORM catalog.update_item(merchant,902002,fixed,rev,150,'USD',false);
 IF catalog.public_offer_comparison(902002,fixed)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Unpublished comparison disclosed'; END IF;
END;
$$;
ROLLBACK;
