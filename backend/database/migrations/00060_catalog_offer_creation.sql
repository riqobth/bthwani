-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION catalog.create_catalogue_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, unit text, price bigint, currency text, quantity integer, available boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF NOT catalog.store_access(subject,target_store) THEN RETURN NULL; END IF;
 IF EXISTS(SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
  WHERE i.store_id=target_store AND i.request_id=request_key) THEN RETURN '404'::jsonb; END IF;
 -- Retrying an existing offer still returns its original receipt after category retirement.
 IF NOT EXISTS(SELECT FROM catalog.store_items WHERE store_id=target_store AND request_id=request_key) THEN
  IF NOT catalog.lock_variant_category(target_store,variant) THEN RETURN '409'::jsonb; END IF;
 END IF;
 RETURN catalog.insert_catalogue_offer(subject,target_store,variant,request_key,unit,price,currency,quantity,available);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.create_catalogue_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, unit text, price bigint, currency text, quantity integer, available boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.create_catalogue_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, unit text, price bigint, currency text, quantity integer, available boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.insert_catalogue_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, unit text, price bigint, currency text, quantity integer, available boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE merchant bigint; code text; result bigint; intent record; sku uuid; stock uuid;
BEGIN
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR unit IS NULL
 OR char_length(unit) NOT BETWEEN 1 AND 40 OR unit<>btrim(unit) OR unit ~ '[[:cntrl:]]'
 OR price IS NULL OR price NOT BETWEEN 0 AND 9007199254740991 OR currency IS NULL OR currency !~ '^[A-Z]{3}$'
 OR quantity IS NULL OR quantity<0 OR available IS NULL THEN RETURN '400'::jsonb; END IF;
 SELECT m.id INTO merchant FROM merchants.store_owners o JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE l.provider_subject=subject AND o.store_id=target_store FOR UPDATE OF m FOR SHARE OF o,l,g;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT i.id,n.variant_id,n.unit,n.price_minor,n.currency,n.stock_qty,n.available INTO intent
 FROM catalog.store_items i JOIN catalog.offer_creation_receipts n ON n.offer_id=i.id
 WHERE i.request_id=request_key AND i.store_id=target_store;
 IF FOUND THEN
  IF intent.variant_id IS DISTINCT FROM variant OR
   (intent.unit,intent.price_minor,intent.currency,intent.stock_qty,intent.available)
   IS DISTINCT FROM (unit,price,currency,quantity,available) THEN RETURN '409'::jsonb; END IF;
  RETURN jsonb_build_object('storeId',target_store,'itemId',intent.id,'variantId',variant,'requestId',request_key);
 END IF;
 IF EXISTS(SELECT FROM catalog.store_items WHERE request_id=request_key) THEN RETURN '409'::jsonb; END IF;
 SELECT v.gtin INTO code FROM catalog.variants v JOIN catalog.products p ON p.id=v.product_id
 WHERE v.id=variant AND (p.scope_store_id IS NULL OR p.scope_store_id=target_store) FOR SHARE OF v,p;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.gtin:'||target_store::text,0));
 IF EXISTS(SELECT FROM catalog.store_skus WHERE store_id=target_store AND variant_id=variant)
 OR (code IS NOT NULL AND EXISTS(SELECT FROM catalog.effective_sku_gtins WHERE store_id=target_store AND gtin=code))
 THEN RETURN '409'::jsonb; END IF;
 INSERT INTO catalog.store_skus(variant_id,store_id) VALUES(variant,target_store) RETURNING id INTO sku;
 stock:=inventory.initialize_available(sku,unit,quantity);
 LOOP
  INSERT INTO catalog.store_items(id,store_id,request_id,sku_id,stock_id,unit,price_minor,currency,available)
  VALUES(nextval('catalog.item_ids'),target_store,request_key,sku,stock,unit,price,currency,available)
  ON CONFLICT(id) DO NOTHING RETURNING id INTO result;
  EXIT WHEN FOUND;
 END LOOP;
 INSERT INTO catalog.offer_creation_receipts(offer_id,variant_id,unit,price_minor,currency,stock_qty,available)
 VALUES(result,variant,unit,price,currency,quantity,available);
 RETURN jsonb_build_object('storeId',target_store,'itemId',result,'variantId',variant,'requestId',request_key);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.insert_catalogue_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, unit text, price bigint, currency text, quantity integer, available boolean) FROM PUBLIC;


-- +goose StatementBegin
CREATE FUNCTION catalog.is_operator(subject uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT EXISTS(SELECT FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
 WHERE l.provider_subject=subject AND o.state='active');
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.is_operator(subject uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.store_access(subject uuid, target bigint) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT EXISTS(SELECT FROM merchants.store_owners o JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id JOIN identity.store_access_grants g
 ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE l.provider_subject=subject AND o.store_id=target);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.store_access(subject uuid, target bigint) FROM PUBLIC;
