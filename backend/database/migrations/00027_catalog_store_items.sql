-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION catalog.bump_stock_offer_revisions(target_stock uuid) RETURNS void
    LANGUAGE sql
    SET search_path TO 'pg_catalog'
    AS $$
    UPDATE catalog.store_items SET revision=revision+1 WHERE stock_id=target_stock;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.bump_stock_offer_revisions(target_stock uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.create_item(subject uuid, target_store bigint, request_key uuid, item_title text, item_unit text, item_price bigint, item_currency text, item_stock integer, item_available boolean) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    merchant bigint;
    result bigint;
    new_sku uuid;
    new_stock uuid;
BEGIN
    SELECT m.id INTO merchant
    FROM merchants.store_owners o
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id
    JOIN identity.store_access_grants g ON g.store_id = o.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
    WHERE l.provider_subject = subject AND o.store_id = target_store
    FOR UPDATE OF m FOR SHARE OF o, l, g;
    IF NOT FOUND THEN RETURN 0; END IF;

    -- A shared-offer intent cannot be replayed as a new private SKU command.
    IF EXISTS (SELECT FROM catalog.store_items i JOIN catalog.shared_offer_intents e ON e.offer_id=i.id WHERE i.request_id=request_key) THEN
        RETURN -1;
    END IF;
    IF EXISTS (SELECT FROM catalog.store_items i JOIN catalog.private_offer_intents e ON e.offer_id=i.id
      WHERE i.request_id=request_key AND e.creation_scope='shared') THEN RETURN -1; END IF;

    -- Known original intent takes precedence over the mutable projection.
    IF EXISTS (
        SELECT FROM catalog.store_items i JOIN catalog.private_offer_intents e ON e.offer_id=i.id
        WHERE i.request_id=request_key
    ) THEN
        SELECT i.id INTO result
        FROM catalog.store_items i JOIN catalog.private_offer_intents e ON e.offer_id=i.id
        WHERE i.request_id=request_key AND i.store_id=target_store
          AND (e.title,e.unit,e.price_minor,e.currency,e.stock_qty,e.available)
              = (item_title,item_unit,item_price,item_currency,item_stock,item_available);
        IF FOUND THEN RETURN result; END IF;
        RETURN -1;
    END IF;

    -- Historical rows have no trustworthy original creation snapshot.
    -- Retain the previous compatibility behavior without inventing evidence.
    SELECT i.id INTO result
    FROM catalog.store_items i
    JOIN catalog.store_skus k ON k.id = i.sku_id AND k.store_id = i.store_id
    JOIN catalog.variants v ON v.id = k.variant_id AND v.store_id = k.store_id
    JOIN catalog.effective_products p ON p.id = v.product_id AND p.store_id = v.store_id
    JOIN inventory.stock s ON s.id = i.stock_id
    WHERE i.request_id = request_key
      AND i.store_id = target_store
      AND (p.title, i.unit, i.price_minor, i.currency, s.available_qty, i.available)
          = (item_title, item_unit, item_price, item_currency, item_stock, item_available);
    IF FOUND THEN RETURN result; END IF;

    IF EXISTS (SELECT 1 FROM catalog.store_items WHERE request_id = request_key) THEN
        RETURN -1;
    END IF;

    new_sku := catalog.initialize_private_sku(target_store, item_title);
    new_stock := inventory.initialize_available(new_sku, item_unit, item_stock);
    LOOP
        INSERT INTO catalog.store_items (id, store_id, request_id, sku_id, stock_id, unit, price_minor, currency, available)
        VALUES (nextval('catalog.item_ids'), target_store, request_key, new_sku, new_stock, item_unit, item_price, item_currency, item_available)
        ON CONFLICT (id) DO NOTHING RETURNING id INTO result;
        EXIT WHEN FOUND;
    END LOOP;
    INSERT INTO catalog.private_offer_intents
        (offer_id,title,unit,price_minor,currency,stock_qty,available)
    VALUES(result,item_title,item_unit,item_price,item_currency,item_stock,item_available);
    RETURN result;
EXCEPTION WHEN unique_violation THEN
    RETURN -1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.create_item(subject uuid, target_store bigint, request_key uuid, item_title text, item_unit text, item_price bigint, item_currency text, item_stock integer, item_available boolean) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.create_shared_catalogue_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, unit text, price bigint, currency text, quantity integer, available boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF NOT catalog.shared_store_access(subject,target_store) THEN RETURN NULL; END IF;
 IF EXISTS(SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
  WHERE i.store_id=target_store AND i.request_id=request_key) THEN RETURN '404'::jsonb; END IF;
 -- Retrying an existing offer still returns its original receipt after category retirement.
 IF NOT EXISTS(SELECT FROM catalog.store_items WHERE store_id=target_store AND request_id=request_key) THEN
  IF NOT catalog.lock_variant_category(target_store,variant) THEN RETURN '409'::jsonb; END IF;
 END IF;
 RETURN catalog.insert_shared_catalogue_offer(subject,target_store,variant,request_key,unit,price,currency,quantity,available);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.create_shared_catalogue_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, unit text, price bigint, currency text, quantity integer, available boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.create_shared_catalogue_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, unit text, price bigint, currency text, quantity integer, available boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.insert_shared_catalogue_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, unit text, price bigint, currency text, quantity integer, available boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE merchant bigint; code text; result bigint; intent record; product uuid; local_variant uuid; sku uuid; stock uuid;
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
 SELECT i.id,coalesce(n.variant_id,p.shared_variant_id) AS variant_id,
  CASE WHEN n.offer_id IS NOT NULL THEN 'shared' ELSE e.creation_scope END AS scope,
  coalesce(n.unit,e.unit) AS unit,coalesce(n.price_minor,e.price_minor) AS price_minor,
  coalesce(n.currency,e.currency) AS currency,coalesce(n.stock_qty,e.stock_qty) AS stock_qty,
  coalesce(n.available,e.available) AS available INTO intent
 FROM catalog.store_items i
 JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
 JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
 JOIN catalog.products p ON p.id=v.product_id AND p.store_id=v.store_id
 LEFT JOIN catalog.shared_catalogue_offer_intents n ON n.offer_id=i.id
 LEFT JOIN catalog.private_offer_intents e ON e.offer_id=i.id
 WHERE i.request_id=request_key AND i.store_id=target_store;
 IF FOUND THEN
  IF intent.scope IS DISTINCT FROM 'shared' OR intent.variant_id IS DISTINCT FROM variant OR
   (intent.unit,intent.price_minor,intent.currency,intent.stock_qty,intent.available)
   IS DISTINCT FROM (unit,price,currency,quantity,available) THEN RETURN '409'::jsonb; END IF;
  RETURN jsonb_build_object('storeId',target_store,'itemId',intent.id,'variantId',variant,'requestId',request_key);
 END IF;
 IF EXISTS(SELECT FROM catalog.store_items WHERE request_id=request_key) THEN RETURN '409'::jsonb; END IF;
 SELECT v.gtin INTO code FROM catalog.shared_variants v JOIN catalog.shared_products p ON p.id=v.product_id
 WHERE v.id=variant AND (p.scope_store_id IS NULL OR p.scope_store_id=target_store) FOR SHARE OF v,p;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.gtin:'||target_store::text,0));
 IF EXISTS(SELECT FROM catalog.products WHERE store_id=target_store AND shared_variant_id=variant)
 OR (code IS NOT NULL AND EXISTS(SELECT FROM catalog.effective_sku_gtins WHERE store_id=target_store AND gtin=code))
 THEN RETURN '409'::jsonb; END IF;
 INSERT INTO catalog.products(store_id,shared_variant_id) VALUES(target_store,variant) RETURNING id INTO product;
 INSERT INTO catalog.variants(product_id,store_id) VALUES(product,target_store) RETURNING id INTO local_variant;
 INSERT INTO catalog.store_skus(variant_id,store_id) VALUES(local_variant,target_store) RETURNING id INTO sku;
 stock:=inventory.initialize_available(sku,unit,quantity);
 LOOP
  INSERT INTO catalog.store_items(id,store_id,request_id,sku_id,stock_id,unit,price_minor,currency,available)
  VALUES(nextval('catalog.item_ids'),target_store,request_key,sku,stock,unit,price,currency,available)
  ON CONFLICT(id) DO NOTHING RETURNING id INTO result;
  EXIT WHEN FOUND;
 END LOOP;
 INSERT INTO catalog.shared_catalogue_offer_intents(offer_id,variant_id,unit,price_minor,currency,stock_qty,available)
 VALUES(result,variant,unit,price,currency,quantity,available);
 RETURN jsonb_build_object('storeId',target_store,'itemId',result,'variantId',variant,'requestId',request_key);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.insert_shared_catalogue_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, unit text, price bigint, currency text, quantity integer, available boolean) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.create_shared_offer(subject uuid, target_store bigint, target_item bigint, request_key uuid, expected bigint, item_price bigint, item_currency text, item_available boolean) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF NOT catalog.shared_store_access(subject,target_store) THEN RETURN 0; END IF;
 IF inventory.is_variable_offer(target_store,target_item) THEN RETURN 0; END IF;
 IF NOT EXISTS(SELECT FROM catalog.store_items WHERE store_id=target_store AND request_id=request_key) THEN
  PERFORM 1 FROM catalog.store_items i JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
   JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
   JOIN catalog.products p ON p.id=v.product_id AND p.store_id=v.store_id
   JOIN catalog.shared_variants sv ON sv.id=p.shared_variant_id JOIN catalog.shared_products sp ON sp.id=sv.product_id
   JOIN catalog.product_categories c ON c.id=sp.category_id AND c.active
   WHERE i.id=target_item AND i.store_id=target_store FOR SHARE OF sp,c;
  IF NOT FOUND THEN RETURN -1; END IF;
 END IF;
DECLARE
    merchant bigint;
    source_item catalog.store_items%ROWTYPE;
    prior RECORD;
    result bigint;
BEGIN
    IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
       OR expected IS NULL OR expected<1 OR item_price IS NULL OR item_price NOT BETWEEN 0 AND 9007199254740991
       OR item_currency IS NULL OR item_currency !~ '^[A-Z]{3}$' OR item_available IS NULL
    THEN RETURN -1; END IF;
    SELECT m.id INTO merchant
    FROM merchants.store_owners o
    JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id
    JOIN identity.store_access_grants g ON g.store_id=o.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
    WHERE l.provider_subject=subject AND o.store_id=target_store
    FOR UPDATE OF m FOR SHARE OF o,l,g;
    IF NOT FOUND THEN RETURN 0; END IF;

    -- The same lock order as checkout: merchant, stock, then offer.
    PERFORM s.id FROM inventory.stock s JOIN catalog.store_items i ON i.stock_id=s.id
    WHERE i.store_id=target_store AND i.id=target_item FOR UPDATE OF s;
    IF NOT FOUND THEN RETURN 0; END IF;
    SELECT * INTO source_item FROM catalog.store_items WHERE store_id=target_store AND id=target_item FOR UPDATE;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT i.id,i.store_id,e.source_item_id,e.source_revision,e.price_minor,e.currency,e.available INTO prior
    FROM catalog.store_items i LEFT JOIN catalog.shared_offer_intents e ON e.offer_id=i.id
    WHERE i.request_id=request_key;
    IF FOUND THEN
        IF (prior.store_id,prior.source_item_id,prior.source_revision,prior.price_minor,prior.currency,prior.available)
           = (target_store,target_item,expected,item_price,item_currency,item_available) THEN
            RETURN prior.id;
        END IF;
        RETURN -1;
    END IF;
    IF source_item.revision<>expected THEN RETURN -1; END IF;

    LOOP
        INSERT INTO catalog.store_items (id,store_id,request_id,sku_id,stock_id,unit,price_minor,currency,available)
        VALUES (nextval('catalog.item_ids'),target_store,request_key,source_item.sku_id,source_item.stock_id,source_item.unit,item_price,item_currency,item_available)
        ON CONFLICT (id) DO NOTHING RETURNING id INTO result;
        EXIT WHEN FOUND;
    END LOOP;
    INSERT INTO catalog.shared_offer_intents (offer_id,source_item_id,source_revision,price_minor,currency,available)
    VALUES (result,target_item,expected,item_price,item_currency,item_available);
    RETURN result;
EXCEPTION WHEN unique_violation THEN
    RETURN -1;
END;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.create_shared_offer(subject uuid, target_store bigint, target_item bigint, request_key uuid, expected bigint, item_price bigint, item_currency text, item_available boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.create_shared_offer(subject uuid, target_store bigint, target_item bigint, request_key uuid, expected bigint, item_price bigint, item_currency text, item_available boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.initialize_private_sku(target_store bigint, product_title text) RETURNS uuid
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    new_product uuid;
    new_variant uuid;
    new_sku uuid;
BEGIN
    INSERT INTO catalog.products (store_id, title)
    VALUES (target_store, product_title) RETURNING id INTO new_product;
    INSERT INTO catalog.variants (product_id, store_id)
    VALUES (new_product, target_store) RETURNING id INTO new_variant;
    INSERT INTO catalog.store_skus (variant_id, store_id)
    VALUES (new_variant, target_store) RETURNING id INTO new_sku;
    RETURN new_sku;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.initialize_private_sku(target_store bigint, product_title text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.operator_legacy_catalogue(subject uuid, after_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
 IF NOT catalog.shared_operator(subject) THEN RETURN NULL; END IF;
 IF after_id IS NULL OR after_id<0 THEN RETURN '400'::jsonb; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('itemId',x.id,'storeId',x.store_id,'storeName',x.name,
  'title',x.title,'gtin',coalesce(x.gtin,''),'revision',x.revision::text) ORDER BY x.id),'[]'::jsonb) INTO result
 FROM (
  SELECT i.id,i.store_id,st.name,p.title,g.gtin,i.revision FROM catalog.store_items i
  JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
  JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
  JOIN catalog.products p ON p.id=v.product_id AND p.store_id=v.store_id
  JOIN merchants.stores st ON st.id=i.store_id
  LEFT JOIN catalog.sku_gtins g ON g.sku_id=k.id
  WHERE p.shared_variant_id IS NULL AND i.id>after_id ORDER BY i.id LIMIT 50
 ) x;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.operator_legacy_catalogue(subject uuid, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.operator_legacy_catalogue(subject uuid, after_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.owner_private_creation(subject uuid, target_store bigint, request_key uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('storeId',i.store_id,'itemId',i.id,'requestId',i.request_id,
  'title',e.title,'unit',e.unit,'priceMinor',e.price_minor,'currency',e.currency,
  'stockQty',e.stock_qty,'available',e.available)
 FROM catalog.store_items i JOIN catalog.private_offer_intents e ON e.offer_id=i.id AND e.creation_scope='private'
 JOIN catalog.owner_items o ON o.id=i.id AND o.store_id=i.store_id
 WHERE o.provider_subject=subject AND i.store_id=target_store AND i.request_id=request_key LIMIT 1;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.owner_private_creation(subject uuid, target_store bigint, request_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.owner_private_creation(subject uuid, target_store bigint, request_key uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.public_offer_option_ids(target bigint, wanted bigint[]) RETURNS bigint[]
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(array_agg(i.id ORDER BY i.id),ARRAY[]::bigint[])
 FROM catalog.store_items i
 JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
 JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
 JOIN catalog.products p ON p.id=v.product_id AND p.store_id=v.store_id
 JOIN catalog.shared_variants sv ON sv.id=p.shared_variant_id
 WHERE i.store_id=target AND i.id=ANY(wanted)
   AND jsonb_array_length(catalog.public_catalogue_selection(target,0,ARRAY[i.id]))=1
   AND EXISTS (
    SELECT FROM catalog.shared_variants sibling
    JOIN catalog.products sp ON sp.shared_variant_id=sibling.id AND sp.store_id=target
    JOIN catalog.variants v2 ON v2.product_id=sp.id AND v2.store_id=sp.store_id
    JOIN catalog.store_skus k2 ON k2.variant_id=v2.id AND k2.store_id=v2.store_id
    JOIN catalog.store_items i2 ON i2.sku_id=k2.id AND i2.store_id=k2.store_id
    WHERE sibling.product_id=sv.product_id AND i2.id<>i.id
      AND jsonb_array_length(catalog.public_catalogue_selection(target,0,ARRAY[i2.id]))=1
   );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_offer_option_ids(target bigint, wanted bigint[]) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_offer_option_ids(target bigint, wanted bigint[]) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.shared_catalogue_page(subject uuid, target_store bigint, term text, after_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
 IF (target_store IS NULL AND NOT catalog.shared_operator(subject)) OR
    (target_store IS NOT NULL AND NOT catalog.shared_store_access(subject,target_store)) THEN RETURN NULL; END IF;
 IF term IS NULL OR char_length(term)>120 OR after_id IS NULL OR after_id<0 THEN RETURN NULL; END IF;
 SELECT coalesce(jsonb_agg(catalog.shared_variant_json(x.id) ORDER BY x.id),'[]'::jsonb) INTO result
 FROM (SELECT v.id FROM catalog.shared_variants v JOIN catalog.shared_products p ON p.id=v.product_id
 WHERE (p.scope_store_id IS NULL OR p.scope_store_id=target_store) AND v.id>after_id
 AND (term='' OR strpos(lower(p.title||' '||p.brand||' '||v.label),lower(term))>0 OR v.gtin=term)
 ORDER BY v.id LIMIT 50) x;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.shared_catalogue_page(subject uuid, target_store bigint, term text, after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.shared_catalogue_page(subject uuid, target_store bigint, term text, after_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.shared_operator(subject uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT EXISTS(SELECT FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
 WHERE l.provider_subject=subject AND o.state='active');
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.shared_operator(subject uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.shared_store_access(subject uuid, target bigint) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT EXISTS(SELECT FROM merchants.store_owners o JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id JOIN identity.store_access_grants g
 ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE l.provider_subject=subject AND o.store_id=target);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.shared_store_access(subject uuid, target bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.update_item(subject uuid, target_store bigint, target_item bigint, expected bigint, item_title text, item_unit text, item_price bigint, item_currency text, item_stock integer, item_available boolean) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_item) THEN RETURN 0; END IF;
 RETURN catalog.update_store_item(subject,target_store,target_item,expected,item_title,item_unit,item_price,item_currency,item_stock,item_available);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.update_item(subject uuid, target_store bigint, target_item bigint, expected bigint, item_title text, item_unit text, item_price bigint, item_currency text, item_stock integer, item_available boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.update_item(subject uuid, target_store bigint, target_item bigint, expected bigint, item_title text, item_unit text, item_price bigint, item_currency text, item_stock integer, item_available boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.update_store_item(subject uuid, target_store bigint, target_item bigint, expected bigint, item_title text, item_unit text, item_price bigint, item_currency text, item_stock integer, item_available boolean) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    current_item catalog.store_items%ROWTYPE;
    current_stock integer;
    current_title text;
BEGIN
    -- Scope the initial stock lock; repeat authorization when locking the offer.
    PERFORM s.id
    FROM inventory.stock s
    JOIN catalog.store_items i ON i.stock_id=s.id
    JOIN merchants.store_owners o ON o.store_id=i.store_id
    JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id
    JOIN identity.store_access_grants g ON g.store_id=i.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
    WHERE l.provider_subject=subject AND i.store_id=target_store AND i.id=target_item
    FOR UPDATE OF s;
    IF NOT FOUND THEN RETURN 0; END IF;
    SELECT i.* INTO current_item
    FROM catalog.store_items i
    JOIN merchants.store_owners o ON o.store_id = i.store_id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id
    JOIN identity.store_access_grants g ON g.store_id = i.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
    WHERE l.provider_subject = subject AND i.store_id = target_store AND i.id = target_item
    FOR UPDATE OF i;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT available_qty INTO STRICT current_stock FROM inventory.stock WHERE id = current_item.stock_id;
    SELECT p.title INTO STRICT current_title
    FROM catalog.store_items i
    JOIN catalog.store_skus k ON k.id = i.sku_id AND k.store_id = i.store_id
    JOIN catalog.variants v ON v.id = k.variant_id AND v.store_id = k.store_id
    JOIN catalog.effective_products p ON p.id = v.product_id AND p.store_id = v.store_id
    WHERE i.id = target_item;
    IF item_title<>current_title
    THEN RETURN -1; END IF;
    IF current_item.revision <> expected THEN
        IF current_item.revision - 1 = expected AND
           (current_title, current_item.unit, current_item.price_minor, current_item.currency, current_stock, current_item.available)
            = (item_title, item_unit, item_price, item_currency, item_stock, item_available)
        THEN
            RETURN current_item.revision;
        END IF;
        RETURN -1;
    END IF;

    IF (item_unit,item_stock) IS DISTINCT FROM (current_item.unit,current_stock)
       AND (inventory.has_counted_lots(current_item.stock_id) OR inventory.stock_in_delivery_custody(current_item.stock_id))
    THEN RETURN -1; END IF;

    IF item_unit IS DISTINCT FROM current_item.unit AND EXISTS
       (SELECT FROM inventory.fixed_sale_packs WHERE stock_id=current_item.stock_id)
    THEN RETURN -1; END IF;

    -- A shared stock's unit cannot be changed by a single offer editor.
    IF item_unit <> current_item.unit THEN
        IF EXISTS (SELECT FROM inventory.stock_shipments WHERE stock_id=current_item.stock_id
            AND received::bigint+returned+lost<quantity)
           OR EXISTS (SELECT FROM catalog.store_items WHERE stock_id=current_item.stock_id AND id<>target_item)
           OR EXISTS (SELECT FROM inventory.stock WHERE parent_stock_id=current_item.stock_id)
           OR EXISTS (SELECT FROM inventory.reservations WHERE stock_id=current_item.stock_id AND state='held')
        THEN RETURN -1; END IF;
    END IF;
    UPDATE catalog.store_items
    SET unit = item_unit,
        price_minor = item_price,
        currency = item_currency,
        available = item_available
    WHERE id = target_item;
    PERFORM inventory.recount_available(current_item.stock_id, item_unit, item_stock);
    PERFORM catalog.bump_stock_offer_revisions(current_item.stock_id);
    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.update_store_item(subject uuid, target_store bigint, target_item bigint, expected bigint, item_title text, item_unit text, item_price bigint, item_currency text, item_stock integer, item_available boolean) FROM PUBLIC;
