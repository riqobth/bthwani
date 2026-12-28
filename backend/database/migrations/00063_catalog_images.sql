-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION catalog.effective_item_images(target_store bigint) RETURNS TABLE(item_id bigint, content bytea, digest text)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT i.id,CASE WHEN shared.variant_id IS NOT NULL THEN shared.content ELSE local.content END,
 CASE WHEN shared.variant_id IS NOT NULL THEN shared.digest ELSE local.digest END
 FROM catalog.store_items i
 JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
 JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
 JOIN catalog.products p ON p.id=v.product_id AND p.store_id=v.store_id
 LEFT JOIN catalog.shared_variant_images shared ON shared.variant_id=p.shared_variant_id
 LEFT JOIN catalog.sku_images local ON local.sku_id=i.sku_id AND local.store_id=i.store_id
 WHERE i.store_id=target_store AND catalog.public_image_visible(target_store,i.id)
 AND (CASE WHEN shared.variant_id IS NOT NULL THEN shared.digest ELSE local.digest END) IS NOT NULL;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.effective_item_images(target_store bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.operator_variant_image(subject uuid, variant bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
 IF NOT catalog.shared_operator(subject) THEN RETURN NULL; END IF;
 IF NOT EXISTS(SELECT FROM catalog.shared_variants WHERE id=variant) THEN RETURN '404'::jsonb; END IF;
 SELECT jsonb_build_object('digest',coalesce(i.digest,''),'base64',coalesce(replace(encode(i.content,'base64'),chr(10),''),'')) INTO result
 FROM catalog.shared_variant_images i WHERE i.variant_id=variant;
 RETURN coalesce(result,'{"digest":"","base64":""}'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.operator_variant_image(subject uuid, variant bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.operator_variant_image(subject uuid, variant bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.owner_image(subject uuid, target_store bigint, target_item bigint) RETURNS bytea
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT im.content FROM catalog.owner_items o JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
 JOIN catalog.sku_images im ON im.sku_id=i.sku_id AND im.store_id=o.store_id
 WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id=target_item;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.owner_image(subject uuid, target_store bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.owner_image(subject uuid, target_store bigint, target_item bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.private_item_image(subject uuid, target_store bigint, target_item bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION catalog.private_item_image(subject uuid, target_store bigint, target_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.private_item_image(subject uuid, target_store bigint, target_item bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.private_variant_image(subject uuid, target_store bigint, variant bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION catalog.private_variant_image(subject uuid, target_store bigint, variant bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.private_variant_image(subject uuid, target_store bigint, variant bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.public_image_visible(target_store bigint, target_item bigint) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT EXISTS(
  SELECT FROM catalog.store_items i
  JOIN merchants.published_stores store ON store.id=i.store_id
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
REVOKE ALL ON FUNCTION catalog.public_image_visible(target_store bigint, target_item bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.public_item_image(target_store bigint, target_item bigint, version text) RETURNS bytea
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT im.content FROM catalog.effective_item_images(target_store) im WHERE im.item_id=target_item AND im.digest=version;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_item_image(target_store bigint, target_item bigint, version text) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_item_image(target_store bigint, target_item bigint, version text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.public_item_images(target_store bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(jsonb_build_object('itemId',im.item_id,'digest',im.digest) ORDER BY im.item_id),'[]'::jsonb)
 FROM catalog.effective_item_images(target_store) im;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_item_images(target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_item_images(target_store bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.public_item_images_for(target_store bigint, items bigint[]) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(jsonb_build_object('itemId',im.item_id,'digest',im.digest) ORDER BY im.item_id),'[]'::jsonb)
 FROM catalog.effective_item_images(target_store) im WHERE cardinality(items) BETWEEN 1 AND 24 AND im.item_id=ANY(items);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_item_images_for(target_store bigint, items bigint[]) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_item_images_for(target_store bigint, items bigint[]) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.set_operator_variant_image(subject uuid, variant bigint, expected text, content_value bytea) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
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
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.set_operator_variant_image(subject uuid, variant bigint, expected text, content_value bytea) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.set_operator_variant_image(subject uuid, variant bigint, expected text, content_value bytea) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.set_owner_image(subject uuid, target_store bigint, target_item bigint, expected text, content_value bytea) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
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
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.set_owner_image(subject uuid, target_store bigint, target_item bigint, expected text, content_value bytea) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.set_private_item_image(subject uuid, target_store bigint, target_item bigint, expected text, content_value bytea, rights text, confirmed boolean) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION catalog.set_private_item_image(subject uuid, target_store bigint, target_item bigint, expected text, content_value bytea, rights text, confirmed boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.set_private_item_image(subject uuid, target_store bigint, target_item bigint, expected text, content_value bytea, rights text, confirmed boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.set_private_variant_image(subject uuid, target_store bigint, variant bigint, expected text, content_value bytea, rights text, confirmed boolean) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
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
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.set_private_variant_image(subject uuid, target_store bigint, variant bigint, expected text, content_value bytea, rights text, confirmed boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.set_private_variant_image(subject uuid, target_store bigint, variant bigint, expected text, content_value bytea, rights text, confirmed boolean) TO scope_runtime;
