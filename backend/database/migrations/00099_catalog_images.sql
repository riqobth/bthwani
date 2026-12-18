-- +goose Up
CREATE TABLE catalog.sku_images (
 sku_id uuid PRIMARY KEY,
 store_id bigint NOT NULL,
 content bytea NOT NULL CHECK(octet_length(content) BETWEEN 16 AND 2097152 AND substring(content FROM 1 FOR 3)=decode('ffd8ff','hex')),
 digest text NOT NULL CHECK(digest=encode(sha256(content),'hex')),
 FOREIGN KEY(sku_id,store_id) REFERENCES catalog.store_skus(id,store_id)
);
REVOKE ALL ON catalog.sku_images FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.owner_image(subject uuid,target_store bigint,target_item bigint)
RETURNS bytea LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT im.content FROM catalog.owner_items o JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
 JOIN catalog.sku_images im ON im.sku_id=i.sku_id AND im.store_id=o.store_id
 WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id=target_item;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.set_owner_image(subject uuid,target_store bigint,target_item bigint,expected text,content_value bytea)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE sku uuid; old_digest text; next_digest text;
BEGIN
 IF expected IS NULL OR (expected<>'' AND expected !~ '^[0-9a-f]{64}$') OR content_value IS NULL
   OR octet_length(content_value)>2097152 OR (octet_length(content_value)>0 AND
   (octet_length(content_value)<16 OR substring(content_value FROM 1 FOR 3)<>decode('ffd8ff','hex'))) THEN RETURN 400; END IF;
 SELECT i.sku_id INTO sku FROM catalog.owner_items o JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
 WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id=target_item FOR UPDATE OF i;
 IF NOT FOUND THEN RETURN 404; END IF;
 PERFORM 1 FROM catalog.store_skus WHERE id=sku FOR UPDATE;
 SELECT digest INTO old_digest FROM catalog.sku_images WHERE sku_id=sku;
 old_digest:=coalesce(old_digest,'');
 next_digest:=CASE WHEN octet_length(content_value)=0 THEN '' ELSE encode(sha256(content_value),'hex') END;
 IF old_digest=next_digest THEN RETURN 200; END IF;
 IF old_digest<>expected THEN RETURN 409; END IF;
 DELETE FROM catalog.sku_images WHERE sku_id=sku;
 IF next_digest<>'' THEN INSERT INTO catalog.sku_images(sku_id,store_id,content,digest)
   VALUES(sku,target_store,content_value,next_digest); END IF;
 RETURN 200;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.public_item_images(target_store bigint) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 WITH visible AS MATERIALIZED (
   SELECT (value->>'id')::bigint AS id FROM jsonb_array_elements(catalog.public_catalogue_with_pickup(target_store))
 )
 SELECT coalesce(jsonb_agg(jsonb_build_object('itemId',i.id,'digest',im.digest) ORDER BY i.id),'[]'::jsonb)
 FROM visible v JOIN catalog.store_items i ON i.id=v.id AND i.store_id=target_store
 JOIN catalog.sku_images im ON im.sku_id=i.sku_id AND im.store_id=i.store_id;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.public_item_image(target_store bigint,target_item bigint,version text) RETURNS bytea
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT im.content FROM catalog.store_items i
 JOIN catalog.sku_images im ON im.sku_id=i.sku_id AND im.store_id=i.store_id
 WHERE i.store_id=target_store AND i.id=target_item AND im.digest=version AND (
   EXISTS(SELECT FROM catalog.public_store_items p WHERE p.store_id=target_store AND p.id=target_item)
   OR EXISTS(SELECT FROM jsonb_array_elements(catalog.public_catalogue_with_pickup(target_store)) p
             WHERE (p.value->>'id')::bigint=target_item)
 );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.owner_image(uuid,bigint,bigint),catalog.set_owner_image(uuid,bigint,bigint,text,bytea),
 catalog.public_item_images(bigint),catalog.public_item_image(bigint,bigint,text) FROM PUBLIC,scope_runtime;
GRANT EXECUTE ON FUNCTION catalog.owner_image(uuid,bigint,bigint),catalog.set_owner_image(uuid,bigint,bigint,text,bytea),
 catalog.public_item_images(bigint),catalog.public_item_image(bigint,bigint,text) TO scope_runtime;
-- +goose Down
-- Forward recovery preserves owner-provided images.
