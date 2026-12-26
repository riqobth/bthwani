-- +goose Up
-- Store-scoped catalogue images follow the variant identity. Shared identities
-- remain controlled by Operators. Promotion snapshots already include digests.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.set_operator_variant_image(subject uuid,variant bigint,expected text,content_value bytea)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE old_digest text; next_digest text;
BEGIN
 IF NOT catalog.shared_operator(subject) THEN RETURN 403; END IF;
 IF expected IS NULL OR (expected<>'' AND expected !~ '^[0-9a-f]{64}$') OR content_value IS NULL
 OR octet_length(content_value)>2097152 OR (octet_length(content_value)>0 AND
 (octet_length(content_value)<16 OR substring(content_value FROM 1 FOR 3)<>decode('ffd8ff','hex'))) THEN RETURN 400; END IF;
 PERFORM p.id FROM catalog.shared_products p JOIN catalog.shared_variants v ON v.product_id=p.id
 WHERE v.id=variant AND p.scope_store_id IS NULL FOR UPDATE OF p;
 IF NOT FOUND THEN RETURN 404; END IF;
 PERFORM 1 FROM catalog.shared_variants WHERE id=variant FOR UPDATE;
 SELECT digest INTO old_digest FROM catalog.shared_variant_images WHERE variant_id=variant;
 old_digest:=coalesce(old_digest,'');
 next_digest:=CASE WHEN octet_length(content_value)=0 THEN '' ELSE encode(sha256(content_value),'hex') END;
 IF old_digest<>next_digest AND old_digest<>expected THEN RETURN 409; END IF;
 INSERT INTO catalog.shared_variant_images(variant_id,content,digest)
 VALUES(variant,nullif(content_value,''::bytea),nullif(next_digest,''))
 ON CONFLICT(variant_id) DO UPDATE SET content=excluded.content,digest=excluded.digest;
 RETURN 200;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION catalog.private_variant_image(subject uuid, target_store bigint, variant bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb;
BEGIN
 IF NOT catalog.shared_store_access(subject,target_store) THEN RETURN NULL; END IF;
 IF NOT EXISTS(SELECT FROM catalog.shared_variants v JOIN catalog.shared_products p ON p.id=v.product_id
  WHERE v.id=variant AND p.scope_store_id=target_store) THEN RETURN '404'::jsonb; END IF;
 SELECT jsonb_build_object('digest',coalesce(i.digest,''),'base64',coalesce(replace(encode(i.content,'base64'),chr(10),''),''))
 INTO result FROM catalog.shared_variant_images i WHERE i.variant_id=variant;
 RETURN coalesce(result,'{"digest":"","base64":""}'::jsonb);
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION catalog.set_private_variant_image(subject uuid,target_store bigint,variant bigint,expected text,content_value bytea,rights text,confirmed boolean)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE product bigint; old_digest text; next_digest text;
BEGIN
 PERFORM m.id FROM merchants.store_owners o JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE l.provider_subject=subject AND o.store_id=target_store FOR UPDATE OF m FOR SHARE OF o,l,g;
 IF NOT FOUND THEN RETURN 403; END IF;
 IF rights IS NULL OR confirmed IS NULL OR (octet_length(content_value)=0 AND (rights<>'' OR confirmed))
 OR (octet_length(content_value)>0 AND
  (NOT confirmed OR char_length(rights) NOT BETWEEN 1 AND 240 OR rights<>btrim(rights) OR rights ~ '[[:cntrl:]]'))
 OR expected IS NULL OR (expected<>'' AND expected !~ '^[0-9a-f]{64}$') OR content_value IS NULL
 OR octet_length(content_value)>2097152 OR (octet_length(content_value)>0 AND
 (octet_length(content_value)<16 OR substring(content_value FROM 1 FOR 3)<>decode('ffd8ff','hex'))) THEN RETURN 400; END IF;
 SELECT p.id INTO product FROM catalog.shared_products p JOIN catalog.shared_variants v ON v.product_id=p.id
 WHERE v.id=variant AND p.scope_store_id=target_store FOR UPDATE OF p;
 IF NOT FOUND THEN RETURN 404; END IF;
 PERFORM 1 FROM catalog.shared_variants WHERE id=variant AND product_id=product FOR UPDATE;
 IF NOT FOUND THEN RETURN 404; END IF;
 SELECT digest INTO old_digest FROM catalog.shared_variant_images WHERE variant_id=variant;
 old_digest:=coalesce(old_digest,'');
 next_digest:=CASE WHEN octet_length(content_value)=0 THEN '' ELSE encode(sha256(content_value),'hex') END;
 IF old_digest=next_digest THEN RETURN 200; END IF;
 IF old_digest<>expected THEN RETURN 409; END IF;
 INSERT INTO catalog.shared_variant_images(variant_id,content,digest)
 VALUES(variant,nullif(content_value,''::bytea),nullif(next_digest,''))
 ON CONFLICT(variant_id) DO UPDATE SET content=excluded.content,digest=excluded.digest;
 INSERT INTO catalog.shared_catalogue_events(product_id,actor,action,details)
 VALUES(product,subject,'private_variant_image',jsonb_build_object('variantId',variant,'digest',next_digest,'storeId',target_store,'rightsReference',rights,'rightsConfirmed',confirmed));
 RETURN 200;
END;
$$;
-- +goose StatementEnd
CREATE TABLE catalog.private_sku_image_events (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 store_id bigint NOT NULL REFERENCES merchants.stores(id),
 item_id bigint NOT NULL REFERENCES catalog.store_items(id),
 actor uuid NOT NULL, digest text NOT NULL, rights_reference text NOT NULL,
 rights_confirmed boolean NOT NULL, recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
REVOKE ALL ON catalog.private_sku_image_events FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION catalog.private_item_image(subject uuid,target_store bigint,target_item bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE variant bigint; image bytea;
BEGIN
 IF NOT catalog.shared_store_access(subject,target_store) THEN RETURN NULL; END IF;
 SELECT o.shared_variant_id INTO variant FROM catalog.owner_items o
 WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id=target_item;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF variant IS NOT NULL THEN RETURN catalog.private_variant_image(subject,target_store,variant); END IF;
 image:=catalog.owner_image(subject,target_store,target_item);
 RETURN jsonb_build_object('digest',coalesce(encode(sha256(image),'hex'),''),
  'base64',coalesce(replace(encode(image,'base64'),chr(10),''),''));
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION catalog.set_private_item_image(subject uuid,target_store bigint,target_item bigint,
 expected text,content_value bytea,rights text,confirmed boolean)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE variant bigint; old_image bytea; result integer; next_digest text;
BEGIN
 PERFORM m.id FROM merchants.store_owners o JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE l.provider_subject=subject AND o.store_id=target_store FOR UPDATE OF m FOR SHARE OF o,l,g;
 IF NOT FOUND THEN RETURN 403; END IF;
 IF rights IS NULL OR confirmed IS NULL OR content_value IS NULL
 OR (octet_length(content_value)=0 AND (rights<>'' OR confirmed)) OR (octet_length(content_value)>0 AND
  (NOT confirmed OR char_length(rights) NOT BETWEEN 1 AND 240 OR rights<>btrim(rights) OR rights ~ '[[:cntrl:]]')) THEN RETURN 400; END IF;
 SELECT o.shared_variant_id INTO variant FROM catalog.owner_items o
 WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id=target_item;
 IF NOT FOUND THEN RETURN 404; END IF;
 IF variant IS NOT NULL THEN
  RETURN catalog.set_private_variant_image(subject,target_store,variant,expected,content_value,rights,confirmed);
 END IF;
 PERFORM 1 FROM catalog.store_items WHERE id=target_item AND store_id=target_store FOR UPDATE;
 old_image:=catalog.owner_image(subject,target_store,target_item);
 result:=catalog.set_owner_image(subject,target_store,target_item,expected,content_value);
 IF result<>200 OR old_image IS NOT DISTINCT FROM nullif(content_value,''::bytea) THEN RETURN result; END IF;
 next_digest:=CASE WHEN octet_length(content_value)=0 THEN '' ELSE encode(sha256(content_value),'hex') END;
 INSERT INTO catalog.private_sku_image_events(store_id,item_id,actor,digest,rights_reference,rights_confirmed)
 VALUES(target_store,target_item,subject,next_digest,rights,confirmed);
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.private_variant_image(uuid,bigint,bigint),
 catalog.set_private_variant_image(uuid,bigint,bigint,text,bytea,text,boolean),
 catalog.private_item_image(uuid,bigint,bigint),
 catalog.set_private_item_image(uuid,bigint,bigint,text,bytea,text,boolean) FROM PUBLIC,scope_runtime;
-- The legacy writer is now reachable only through the rights checked wrapper.
REVOKE EXECUTE ON FUNCTION catalog.set_owner_image(uuid,bigint,bigint,text,bytea) FROM PUBLIC,scope_runtime;
GRANT EXECUTE ON FUNCTION catalog.private_variant_image(uuid,bigint,bigint),
 catalog.set_private_variant_image(uuid,bigint,bigint,text,bytea,text,boolean),
 catalog.private_item_image(uuid,bigint,bigint),
 catalog.set_private_item_image(uuid,bigint,bigint,text,bytea,text,boolean) TO scope_runtime;
-- +goose Down
-- Keep image data and audit history during forward recovery.
