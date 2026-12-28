-- A published variable offer must be found through every discovery entry point.
BEGIN;
INSERT INTO identity.people(id) VALUES (907001);
INSERT INTO identity.identity_links(provider_subject,person_id)
 VALUES ('00000000-0000-4000-8000-000000902002',902002),
 ('00000000-0000-4000-8000-000000907001',907001);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (902002,902002);
INSERT INTO operators.operators(id,person_id,state) VALUES (907001,907001,'active');
DO $test$
DECLARE cat jsonb; product jsonb; offer jsonb; snapshot jsonb; item bigint; category_id bigint; owner uuid:='00000000-0000-4000-8000-000000902002';
 operator_subject uuid:='00000000-0000-4000-8000-000000907001';
BEGIN
 cat:=catalog.manage_product_category(operator_subject,'create',0,'00000000-0000-4000-8000-000000907002',NULL,
  '{"nameAr":"تصنيف قياس تجريبي","nameEn":"Measured probe","aliases":[],"active":true,"parentId":null,"sortOrder":10,"icon":"grid"}');
 IF jsonb_typeof(cat) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Category: %',cat; END IF;
 product:=catalog.create_categorized_public_product(operator_subject,'00000000-0000-4000-8000-000000907003',
  (cat->>'id')::bigint,'Synthetic measured product','','Unit','{}','04006381333948');
 IF jsonb_typeof(product) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Product: %',product; END IF;
 offer:=catalog.create_variable_sale_offer(owner,902002,(product->>'variantId')::bigint,
  '00000000-0000-4000-8000-000000907004','mass',200,'USD',10000,true);
 IF jsonb_typeof(offer) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Offer: %',offer; END IF;
 item:=(offer->>'itemId')::bigint;
 category_id:=(cat->>'id')::bigint;
 snapshot:=catalog.public_variable_offer(902002,item);
 IF snapshot IS NULL OR snapshot->>'rateMinor' IS DISTINCT FROM '200' OR
    snapshot->>'availableBase' IS DISTINCT FROM '10000' THEN
  RAISE EXCEPTION 'Direct measured offer missing or incorrect: %',snapshot;
 END IF;
 IF merchants.set_marketplace_consent(owner,902002,1,true)<>2 THEN
  RAISE EXCEPTION 'Could not enable discovery';
 END IF;
 IF NOT EXISTS(SELECT FROM jsonb_array_elements(catalog.discovery_search_offers('Synthetic',0)) x WHERE x=snapshot) OR
    NOT EXISTS(SELECT FROM jsonb_array_elements(catalog.discovery_search_offers('Synthetic',0)) x WHERE x->>'id'='902002') OR
    catalog.discovery_category_offers(category_id,0) IS DISTINCT FROM jsonb_build_array(snapshot) OR
    catalog.discovery_variable_barcode_offers('04006381333948',0) IS DISTINCT FROM jsonb_build_array(snapshot) THEN
  RAISE EXCEPTION 'Discovery does not return the same measured offer alongside discrete offers';
 END IF;
 IF catalog.discovery_category_offers(category_id,1) IS DISTINCT FROM '[]'::jsonb THEN
  RAISE EXCEPTION 'Category paging repeated a measured offer';
 END IF;
 IF merchants.set_marketplace_consent(owner,902002,2,false)<>3 THEN
  RAISE EXCEPTION 'Could not withdraw discovery';
 END IF;
 IF catalog.public_variable_offer(902002,item) IS DISTINCT FROM snapshot OR
    catalog.discovery_search_offers('Synthetic measured product',0) IS DISTINCT FROM '[]'::jsonb OR
    catalog.discovery_category_offers(category_id,0) IS DISTINCT FROM '[]'::jsonb OR
    catalog.discovery_variable_barcode_offers('04006381333948',0) IS DISTINCT FROM '[]'::jsonb THEN
  RAISE EXCEPTION 'Withdrawal did not affect only discovery';
 END IF;
END $test$;
ROLLBACK;
