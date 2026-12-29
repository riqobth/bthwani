-- Store consent controls every marketplace Offer projection independently of indexing.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO catalog.product_categories(id,name_ar,name_en,aliases) OVERRIDING SYSTEM VALUE
 VALUES(902010,'فئة اختبار الظهور','Visibility test',ARRAY[]::text[]);
UPDATE catalog.products SET category_id=902010 WHERE id=902003;
SET LOCAL session_replication_role=origin;
DO $test$
DECLARE source jsonb; review jsonb; enabled boolean; indexed boolean; found_offer boolean;
BEGIN
 source:=catalog.public_catalogue_lookup(902002,ARRAY[902002::bigint]);
 IF jsonb_array_length(source)<>1 THEN RAISE EXCEPTION 'Published catalogue is unavailable'; END IF;
 FOREACH indexed IN ARRAY ARRAY[false,true] LOOP
  FOREACH enabled IN ARRAY ARRAY[false,true,false] LOOP
   UPDATE merchants.store_drafts SET marketplace_consent=enabled,search_indexing_enabled=indexed WHERE store_id=902002;
   IF NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=902002) OR
    EXISTS(SELECT FROM merchants.discoverable_stores WHERE id=902002) IS DISTINCT FROM enabled OR
    EXISTS(SELECT FROM merchants.search_indexable_stores WHERE id=902002) IS DISTINCT FROM indexed THEN
    RAISE EXCEPTION 'Publication, marketplace and indexing diverged'; END IF;
   IF catalog.public_catalogue_lookup(902002,ARRAY[902002::bigint]) IS DISTINCT FROM source THEN
    RAISE EXCEPTION 'Discovery changed the direct catalogue'; END IF;
   review:=catalog.basket_review(902002,ARRAY[902002::bigint],0);
   IF jsonb_typeof(review) IS DISTINCT FROM 'object' OR review->'source' IS DISTINCT FROM source THEN
    RAISE EXCEPTION 'Published source Store cannot be reviewed: %',review; END IF;
   SELECT EXISTS(SELECT FROM jsonb_array_elements(catalog.discovery_search_offers(source#>>'{0,title}',0)) x
    WHERE x->>'id'='902002') INTO found_offer;
   IF found_offer IS DISTINCT FROM enabled OR
    EXISTS(SELECT FROM jsonb_array_elements(catalog.discovery_barcode_offers('04006381333931',0)) x
     WHERE x->>'id'='902002') IS DISTINCT FROM enabled OR
    EXISTS(SELECT FROM jsonb_array_elements(catalog.discovery_category_offers(902010,0)) x
     WHERE x->>'id'='902002') IS DISTINCT FROM enabled THEN
    RAISE EXCEPTION 'Marketplace search, barcode or category ignored Store consent'; END IF;
  END LOOP;
 END LOOP;
 UPDATE merchants.store_drafts SET stage='draft',published_at=NULL WHERE store_id=902002;
 IF EXISTS(SELECT FROM merchants.published_stores WHERE id=902002) OR
  EXISTS(SELECT FROM merchants.discoverable_stores WHERE id=902002) OR
  EXISTS(SELECT FROM merchants.search_indexable_stores WHERE id=902002) OR
  catalog.basket_review(902002,ARRAY[902002::bigint],0) IS DISTINCT FROM '404'::jsonb THEN
  RAISE EXCEPTION 'Unpublished Store remains public'; END IF;
END;
$test$;
ROLLBACK;
