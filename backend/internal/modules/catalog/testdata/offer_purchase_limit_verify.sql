BEGIN;
INSERT INTO identity.identity_links(provider_subject,person_id)
 VALUES('00000000-0000-4000-8000-000000902002',902002);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(902002,902002);
DO $$
DECLARE
 owner_id uuid:='00000000-0000-4000-8000-000000902002';
 customer uuid:='00000000-0000-4000-8000-000000902001';
 outsider uuid:='00000000-0000-4000-8000-000000902003';
 rev bigint; result bigint; order_id bigint; measured jsonb; measured_id bigint;
 measured_rev bigint; bundle jsonb; recipe uuid; published jsonb;
 draft jsonb; draft_token uuid; review jsonb; review_key uuid; category jsonb; product jsonb;
BEGIN
 SELECT revision INTO STRICT rev FROM catalog.store_items WHERE id=902002;
 IF catalog.set_offer_purchase_limit(outsider,902002,902002,rev,2)<>0 OR
  catalog.set_offer_purchase_limit(owner_id,902002,902002,rev,0)<>-2 THEN
  RAISE EXCEPTION 'Purchase limit authorization or validation failed'; END IF;
 result:=catalog.set_offer_purchase_limit(owner_id,902002,902002,rev,2);
 IF result<>rev+1 OR catalog.set_offer_purchase_limit(owner_id,902002,902002,rev,2)<>result OR
  catalog.set_offer_purchase_limit(owner_id,902002,902002,rev,3)<>-1 THEN
  RAISE EXCEPTION 'Purchase limit revision or replay failed'; END IF;
 -- A bundle is constrained by the same offer limit.
 bundle:=catalog.save_bundle_recipe(owner_id,902002,gen_random_uuid(),'Synthetic bundle',ARRAY[902002::bigint],ARRAY[1]);
 recipe:=(bundle->>'id')::uuid;
 published:=catalog.set_bundle_publication(owner_id,902002,recipe,gen_random_uuid(),0,true);
 IF jsonb_typeof(published) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Bundle publication failed: %',published; END IF;
 bundle:=catalog.public_bundle_recipe(recipe,902002);
 IF bundle->>'maxBundles' IS DISTINCT FROM '2' OR bundle#>>'{components,0,offer,purchaseLimit}' IS DISTINCT FROM '2' THEN
  RAISE EXCEPTION 'Bundle ignored the offer limit: %',bundle; END IF;
 -- A previously reviewed draft must obey the current limit at confirmation.
 draft:=commerce.create_store_draft_order(owner_id,902002,ARRAY[902002::bigint],ARRAY[2],NULL,24);
 draft_token:=(draft->>'reviewToken')::uuid;
 IF draft_token IS NULL THEN RAISE EXCEPTION 'Draft creation failed: %',draft; END IF;
 review_key:=gen_random_uuid();
 review:=jsonb_build_object('requestId',review_key,'draftToken',draft_token,'storeId',902002,
  'items',jsonb_build_array(jsonb_build_object('itemId',902002,'quantity',2,'expected',
   jsonb_build_object('title',draft->'items'->0->>'title','unit',draft->'items'->0->>'unit',
    'currency',draft->>'currency','priceMinor',(draft->'items'->0->>'unitPriceMinor')::bigint))),
  'expectedTotalMinor',(draft->>'subtotalMinor')::bigint,'handoverMethod','pickup');
 IF commerce.save_checkout_attempt(customer,review_key,review)<>1 THEN RAISE EXCEPTION 'Draft review save failed'; END IF;
 SELECT revision INTO STRICT rev FROM catalog.store_items WHERE id=902002;
 result:=catalog.set_offer_purchase_limit(owner_id,902002,902002,rev,1);
 IF commerce.create_order_with_tender(customer,902002,review_key,ARRAY[902002::bigint],ARRAY[2],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false)<>-7 OR
  EXISTS(SELECT FROM commerce.draft_orders WHERE review_token=draft_token AND converted_order_id IS NOT NULL) THEN
  RAISE EXCEPTION 'Over-limit draft converted'; END IF;
 result:=catalog.set_offer_purchase_limit(owner_id,902002,902002,result,NULL);
 SELECT revision INTO STRICT rev FROM catalog.store_items WHERE id=902002;
 IF catalog.set_offer_purchase_limit(owner_id,902002,902002,rev,2)<>rev+1 THEN
  RAISE EXCEPTION 'Could not restore limit for checkout'; END IF;
 IF commerce.create_order_with_tender(customer,902002,'00000000-0000-4000-8000-000000982001',
  ARRAY[902002::bigint],ARRAY[3],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false)<>-7 OR
  EXISTS(SELECT FROM commerce.orders WHERE request_id='00000000-0000-4000-8000-000000982001') THEN
  RAISE EXCEPTION 'Over-limit checkout wrote an order'; END IF;
 order_id:=commerce.create_order_with_tender(customer,902002,'00000000-0000-4000-8000-000000982002',
  ARRAY[902002::bigint],ARRAY[2],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false);
 IF order_id<=0 THEN RAISE EXCEPTION 'Within-limit checkout failed: %',order_id; END IF;
 SELECT revision INTO STRICT result FROM catalog.store_items WHERE id=902002;
 rev:=catalog.set_offer_purchase_limit(owner_id,902002,902002,result,1);
 IF rev<>result+1 OR commerce.create_order_with_tender(customer,902002,'00000000-0000-4000-8000-000000982002',
  ARRAY[902002::bigint],ARRAY[2],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false)<>order_id THEN
  RAISE EXCEPTION 'Committed order replay changed after limit update'; END IF;
 result:=catalog.set_offer_purchase_limit(owner_id,902002,902002,rev,NULL);
 IF result<>rev+1 OR (SELECT purchase_limit FROM catalog.store_items WHERE id=902002) IS NOT NULL THEN
  RAISE EXCEPTION 'Purchase limit removal failed'; END IF;
 -- Measured limits are expressed in the canonical base unit and advance offer terms.
 category:=catalog.manage_product_category('00000000-0000-4000-8000-000000000101','create',0,gen_random_uuid(),NULL,
  '{"nameAr":"تصنيف حد القياس","nameEn":"Limit test","aliases":[],"active":true,"parentId":null,"sortOrder":10,"icon":"grid"}');
 product:=catalog.create_categorized_public_product('00000000-0000-4000-8000-000000000101',gen_random_uuid(),
  (category->>'id')::bigint,'منتج حد القياس','','غرام','{}','');
 measured:=catalog.create_variable_sale_offer(owner_id,902002,(product->>'variantId')::bigint,gen_random_uuid(),'mass',200,'USD',10000,true);
 IF jsonb_typeof(measured) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Measured creation failed: %',measured; END IF;
 measured_id:=(measured->>'itemId')::bigint;
 SELECT revision INTO STRICT rev FROM catalog.store_items WHERE id=measured_id;
 SELECT revision INTO STRICT measured_rev FROM catalog.variable_offer_terms WHERE item_id=measured_id;
 result:=catalog.set_offer_purchase_limit(owner_id,902002,measured_id,rev,1000);
 IF result<>rev+1 OR
  (SELECT revision FROM catalog.variable_offer_terms WHERE item_id=measured_id)<>measured_rev+1 OR
  catalog.public_variable_offer(902002,measured_id)->>'purchaseLimit' IS DISTINCT FROM '1000' THEN
  RAISE EXCEPTION 'Measured limit or terms revision failed'; END IF;
 measured_rev:=measured_rev+1;
 IF commerce.create_order_on_stock_typed(customer,902002,gen_random_uuid(),ARRAY[measured_id],ARRAY[1001],
  'pickup',NULL,NULL,NULL,NULL,'mass',measured_rev,200,'USD')<>-7 THEN
  RAISE EXCEPTION 'Measured over-limit checkout accepted'; END IF;
 IF commerce.create_order_on_stock_typed(customer,902002,gen_random_uuid(),ARRAY[measured_id],ARRAY[1000],
  'pickup',NULL,NULL,NULL,NULL,'mass',measured_rev,200,'USD')<=0 THEN
  RAISE EXCEPTION 'Measured within-limit checkout failed'; END IF;
END $$;
SET LOCAL ROLE scope_runtime;
DO $$
BEGIN
 IF NOT EXISTS(SELECT FROM catalog.owner_offer_purchase_limits
   WHERE provider_subject='00000000-0000-4000-8000-000000902002' AND store_id=902002 AND id=902002) THEN
  RAISE EXCEPTION 'Runtime owner limit readback failed'; END IF;
END $$;
RESET ROLE;
ROLLBACK;
