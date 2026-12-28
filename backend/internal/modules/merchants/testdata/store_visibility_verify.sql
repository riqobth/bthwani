-- The checkout fixture provides a published Store with saleable stock.
BEGIN;
DO $test$
DECLARE
 source jsonb;
 review jsonb;
 enabled boolean;
BEGIN
 source:=catalog.public_catalogue_lookup(902002,ARRAY[902002::bigint]);
 IF jsonb_array_length(source)<>1 THEN RAISE EXCEPTION 'Direct catalogue is unavailable'; END IF;
 FOREACH enabled IN ARRAY ARRAY[false,true,false] LOOP
  UPDATE merchants.store_drafts SET marketplace_consent=enabled WHERE store_id=902002;
  IF NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=902002) OR
     EXISTS(SELECT FROM merchants.discoverable_stores WHERE id=902002) IS DISTINCT FROM enabled THEN
   RAISE EXCEPTION 'Publication and discovery visibility diverged';
  END IF;
  IF catalog.public_catalogue_lookup(902002,ARRAY[902002::bigint]) IS DISTINCT FROM source THEN
   RAISE EXCEPTION 'Discovery changed the public catalogue';
  END IF;
  review:=catalog.marketplace_basket_review(902002,ARRAY[902002::bigint],0);
  IF jsonb_typeof(review) IS DISTINCT FROM 'object' OR review->'source' IS DISTINCT FROM source THEN
   RAISE EXCEPTION 'Published source Store cannot be reviewed: %',review;
  END IF;
 END LOOP;
 UPDATE merchants.store_drafts SET stage='draft',published_at=NULL WHERE store_id=902002;
 IF EXISTS(SELECT FROM merchants.published_stores WHERE id=902002) OR
    EXISTS(SELECT FROM merchants.discoverable_stores WHERE id=902002) OR
    catalog.marketplace_basket_review(902002,ARRAY[902002::bigint],0) IS DISTINCT FROM '404'::jsonb THEN
  RAISE EXCEPTION 'Unpublished Store remains public';
 END IF;
END;
$test$;
ROLLBACK;
