-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION catalog.public_image_visible(target_store bigint,target_item bigint)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT EXISTS(
  SELECT FROM catalog.store_items i
  JOIN merchants.direct_stores store ON store.id=i.store_id
  JOIN inventory.stock s ON s.id=i.stock_id
  WHERE i.store_id=target_store AND i.id=target_item AND i.available AND
   (s.available_qty>0 OR (store.pickup_enabled AND EXISTS(
    SELECT FROM inventory.stock located
    JOIN merchants.available_pickup_branches pub ON pub.store_id=located.branch_store_id AND pub.id=located.branch_id
    WHERE located.parent_stock_id=s.id AND located.available_qty>0
   )))
 );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_image_visible(bigint,bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.public_item_images_for(target_store bigint,items bigint[])
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT coalesce(jsonb_agg(jsonb_build_object('itemId',i.id,'digest',im.digest) ORDER BY i.id),'[]'::jsonb)
 FROM catalog.store_items i
 JOIN catalog.sku_images im ON im.sku_id=i.sku_id AND im.store_id=i.store_id
 WHERE i.store_id=target_store AND cardinality(items) BETWEEN 1 AND 24 AND i.id=ANY(items)
  AND catalog.public_image_visible(target_store,i.id);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_item_images_for(bigint,bigint[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.public_item_images_for(bigint,bigint[]) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.public_item_image(target_store bigint,target_item bigint,version text)
RETURNS bytea LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT im.content FROM catalog.store_items i
 JOIN catalog.sku_images im ON im.sku_id=i.sku_id AND im.store_id=i.store_id
 WHERE i.store_id=target_store AND i.id=target_item AND im.digest=version
  AND catalog.public_image_visible(target_store,target_item);
$$;
-- +goose StatementEnd
-- +goose Down
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.public_item_image(target_store bigint,target_item bigint,version text)
RETURNS bytea LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT im.content FROM catalog.store_items i
 JOIN catalog.sku_images im ON im.sku_id=i.sku_id AND im.store_id=i.store_id
 WHERE i.store_id=target_store AND i.id=target_item AND im.digest=version AND (
   EXISTS(SELECT FROM catalog.public_store_items p WHERE p.store_id=target_store AND p.id=target_item)
   OR EXISTS(SELECT FROM jsonb_array_elements(catalog.public_catalogue_with_pickup(target_store)) p
             WHERE (p.value->>'id')::bigint=target_item)
 );
$$;
-- +goose StatementEnd
DROP FUNCTION catalog.public_item_images_for(bigint,bigint[]);
DROP FUNCTION catalog.public_image_visible(bigint,bigint);
