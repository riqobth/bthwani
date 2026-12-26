-- Run against a local synthetic database. The transaction rolls back all selections.
BEGIN;
DO $$
<<qualification>>
DECLARE item bigint; store bigint; first_subject uuid; second_subject uuid; unknown uuid:=gen_random_uuid();
 result jsonb; expected jsonb;
BEGIN
 SELECT p.id,p.store_id INTO item,store FROM catalog.public_store_items p ORDER BY p.id LIMIT 1;
 SELECT provider_subject INTO first_subject FROM identity.identity_links ORDER BY person_id LIMIT 1;
 SELECT provider_subject INTO second_subject FROM identity.identity_links WHERE provider_subject<>first_subject ORDER BY person_id LIMIT 1;
 IF item IS NULL OR first_subject IS NULL OR second_subject IS NULL THEN RAISE EXCEPTION 'Synthetic offers and identities required'; END IF;
 IF has_table_privilege('scope_runtime','discovery.offer_favorites','SELECT') THEN RAISE EXCEPTION 'Favorites table exposed'; END IF;
 IF discovery.offer_favorite_state(unknown,item,true)<>'404'::jsonb OR
  discovery.select_offer_favorites(unknown,NULL,NULL,NULL)<>'404'::jsonb THEN RAISE EXCEPTION 'Unknown identity accepted'; END IF;
 result:=discovery.offer_favorite_state(first_subject,item,true);
 IF result->>'saved' IS DISTINCT FROM 'true' OR discovery.offer_favorite_state(first_subject,item,true)<>result
  THEN RAISE EXCEPTION 'Save must be idempotent'; END IF;
 IF discovery.offer_favorite_state(second_subject,item,NULL)->>'saved' IS DISTINCT FROM 'false'
  THEN RAISE EXCEPTION 'Favorite leaked between identities'; END IF;
 result:=discovery.select_offer_favorites(first_subject,NULL,ARRAY[item],NULL);
 IF jsonb_array_length(result->'items')<>1 OR (result->'items'->0->>'itemId')::bigint<>item OR
  discovery.select_offer_favorites(first_subject,NULL,NULL,store)->'items'<>result->'items'
  THEN RAISE EXCEPTION 'Selection or Store filter failed'; END IF;
 IF discovery.select_offer_favorites(first_subject,1,ARRAY[item],NULL)<>'400'::jsonb OR
  discovery.select_offer_favorites(first_subject,NULL,ARRAY[item,item],NULL)<>'400'::jsonb
  THEN RAISE EXCEPTION 'Invalid selection accepted'; END IF;
 IF discovery.offer_favorite_state(first_subject,item,false)->>'saved' IS DISTINCT FROM 'false' OR
  discovery.offer_favorite_state(first_subject,item,false)->>'saved' IS DISTINCT FROM 'false'
  THEN RAISE EXCEPTION 'Removal must be idempotent'; END IF;
 SELECT coalesce(jsonb_agg(item_id ORDER BY n DESC,item_id),'[]'::jsonb) INTO expected FROM (
  SELECT i.item_id,count(*) n FROM commerce.orders o JOIN commerce.order_items i ON i.order_id=o.id
  JOIN catalog.public_store_items p ON p.id=i.item_id AND p.store_id=store
  WHERE o.store_id=store AND o.status='completed' AND o.created_at>=now()-interval '30 days'
  GROUP BY i.item_id ORDER BY count(*) DESC,i.item_id LIMIT 50
 ) ranked;
 IF discovery.popular_offers(store)<>expected THEN RAISE EXCEPTION 'Popularity ranking differs from completed orders'; END IF;
 IF discovery.popular_offers(9007199254740991)<>'404'::jsonb THEN RAISE EXCEPTION 'Unknown Store accepted'; END IF;
END $$;
ROLLBACK;
