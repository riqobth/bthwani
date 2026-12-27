-- +goose Up
SET LOCAL check_function_bodies = off;
-- +goose StatementBegin
CREATE FUNCTION catalog.add_shared_product_variant(subject uuid, target_product bigint, expected bigint, product_title text, product_brand text, variant_label text, attrs jsonb, code text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE category bigint; current_category bigint;
BEGIN
 IF NOT catalog.lock_category_operator(subject) THEN RETURN NULL; END IF;
 IF target_product IS NULL OR target_product<1 THEN RETURN '400'::jsonb; END IF;
 SELECT category_id INTO category FROM catalog.shared_products WHERE id=target_product AND scope_store_id IS NULL;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF category IS NULL THEN RETURN '409'::jsonb; END IF;
 PERFORM 1 FROM catalog.product_categories WHERE id=category AND active FOR SHARE;
 IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
 SELECT category_id INTO current_category FROM catalog.shared_products
 WHERE id=target_product AND scope_store_id IS NULL FOR UPDATE;
 IF NOT FOUND OR current_category IS DISTINCT FROM category THEN RETURN '409'::jsonb; END IF;
 RETURN catalog.save_shared_product(subject,target_product,expected,product_title,product_brand,variant_label,attrs,code);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.advance_variable_offer_terms() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF (NEW.price_minor,NEW.currency,NEW.available,NEW.unit) IS DISTINCT FROM
    (OLD.price_minor,OLD.currency,OLD.available,OLD.unit) THEN
  UPDATE catalog.variable_offer_terms SET revision=revision+1 WHERE item_id=NEW.id;
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.assign_product_category(subject uuid, product bigint, expected bigint, category bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE p catalog.shared_products%ROWTYPE; c catalog.product_categories%ROWTYPE;
BEGIN
 IF NOT catalog.lock_category_operator(subject) THEN RETURN NULL; END IF;
 IF category IS NULL THEN RETURN '400'::jsonb; END IF;
 IF category IS NOT NULL THEN
  SELECT * INTO c FROM catalog.product_categories WHERE id=category FOR SHARE;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
 END IF;
 SELECT * INTO p FROM catalog.shared_products WHERE id=product FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF expected IS NULL OR expected<>p.revision THEN RETURN '409'::jsonb; END IF;
 IF p.category_id IS NOT DISTINCT FROM category THEN RETURN jsonb_build_object('revision',p.revision::text); END IF;
 IF category IS NOT NULL AND NOT c.active THEN RETURN '409'::jsonb; END IF;
 UPDATE catalog.shared_products SET category_id=category,revision=revision+1 WHERE id=product;
 UPDATE catalog.store_items i SET revision=i.revision+1 FROM catalog.store_skus k
 JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
 JOIN catalog.products pr ON pr.id=v.product_id AND pr.store_id=v.store_id
 JOIN catalog.shared_variants sv ON sv.id=pr.shared_variant_id
 WHERE i.sku_id=k.id AND sv.product_id=product;
 INSERT INTO catalog.shared_catalogue_events(product_id,actor,action,details)
 VALUES(product,subject,'assign_category',jsonb_build_object('previous',p.category_id,'categoryId',category));
 RETURN jsonb_build_object('revision',(p.revision+1)::text);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.bump_stock_offer_revisions(target_stock uuid) RETURNS void
    LANGUAGE sql
    SET search_path TO 'pg_catalog'
    AS $$
    UPDATE catalog.store_items SET revision=revision+1 WHERE stock_id=target_stock;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.bundle_owner(subject uuid, target_store bigint) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 PERFORM m.id FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE o.store_id=target_store AND l.provider_subject=subject FOR SHARE OF o,m,l,g;
 RETURN FOUND;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.bundle_publication(subject uuid, target_store bigint, recipe uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF NOT catalog.bundle_owner(subject,target_store) OR NOT EXISTS
 (SELECT FROM catalog.bundle_recipes WHERE id=recipe AND store_id=target_store) THEN RETURN '404'::jsonb; END IF;
 RETURN (SELECT jsonb_build_object('recipeId',recipe,'published',coalesce(p.published,false),'revision',coalesce(p.revision,0))
 FROM catalog.bundle_recipes r LEFT JOIN catalog.bundle_publications p ON p.recipe_id=r.id WHERE r.id=recipe);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.bundle_recipe_json(target uuid) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('id',r.id,'storeId',r.store_id,'requestId',r.request_id,'name',r.name,
  'components',coalesce((SELECT jsonb_agg(jsonb_build_object('itemId',c.item_id,'quantity',c.quantity) ORDER BY c.item_id)
  FROM catalog.bundle_recipe_components c WHERE c.recipe_id=r.id),'[]'::jsonb))
 FROM catalog.bundle_recipes r WHERE r.id=target;
$$;
-- +goose StatementEnd

CREATE TABLE catalog.product_categories (
    id bigint NOT NULL,
    name_ar text NOT NULL,
    name_en text NOT NULL,
    aliases text[] NOT NULL,
    active boolean DEFAULT true NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    parent_id bigint,
    sort_order integer DEFAULT 0 NOT NULL,
    icon text DEFAULT 'grid'::text NOT NULL,
    CONSTRAINT category_not_own_parent CHECK ((parent_id IS DISTINCT FROM id)),
    CONSTRAINT product_categories_aliases_check CHECK ((cardinality(aliases) <= 8)),
    CONSTRAINT product_categories_icon_check CHECK (((icon = ANY (ARRAY['grid'::text, 'shopping-bag'::text, 'shopping-cart'::text, 'coffee'::text, 'heart'::text, 'smartphone'::text, 'home'::text, 'droplet'::text, 'book'::text, 'package'::text, 'briefcase'::text, 'gift'::text, 'truck'::text, 'map'::text, 'plus-circle'::text, 'sun'::text, 'monitor'::text, 'shirt'::text, 'star'::text, 'tool'::text, 'layers'::text, 'music'::text, 'camera'::text, 'tag'::text])) OR (icon ~ '^image:[0-9a-f]{64}$'::text))),
    CONSTRAINT product_categories_name_ar_check CHECK (((char_length(name_ar) >= 1) AND (char_length(name_ar) <= 120))),
    CONSTRAINT product_categories_name_en_check CHECK ((char_length(name_en) <= 120)),
    CONSTRAINT product_categories_revision_check CHECK ((revision > 0)),
    CONSTRAINT product_categories_sort_order_check CHECK (((sort_order >= 0) AND (sort_order <= 10000)))
);

-- +goose StatementBegin
CREATE FUNCTION catalog.category_json(c catalog.product_categories) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('id',c.id,'nameAr',c.name_ar,'nameEn',c.name_en,'aliases',c.aliases,
  'active',c.active,'revision',c.revision::text,'parentId',c.parent_id,'sortOrder',c.sort_order,'icon',c.icon);
$$;
-- +goose StatementEnd

CREATE TABLE catalog.product_category_requests (
    id bigint NOT NULL,
    request_id uuid NOT NULL,
    store_id bigint NOT NULL,
    submitted_by uuid NOT NULL,
    name_ar text NOT NULL,
    parent_id bigint,
    state text DEFAULT 'pending'::text NOT NULL,
    category_id bigint,
    note text DEFAULT ''::text NOT NULL,
    reviewed_by uuid,
    revision bigint DEFAULT 1 NOT NULL,
    CONSTRAINT product_category_requests_check CHECK ((((state = 'pending'::text) AND (reviewed_by IS NULL) AND (category_id IS NULL)) OR ((state = 'approved'::text) AND (reviewed_by IS NOT NULL) AND (category_id IS NOT NULL)) OR ((state = 'rejected'::text) AND (reviewed_by IS NOT NULL) AND (category_id IS NULL)))),
    CONSTRAINT product_category_requests_name_ar_check CHECK (((char_length(name_ar) >= 1) AND (char_length(name_ar) <= 120))),
    CONSTRAINT product_category_requests_note_check CHECK ((char_length(note) <= 500)),
    CONSTRAINT product_category_requests_state_check CHECK ((state = ANY (ARRAY['pending'::text, 'approved'::text, 'rejected'::text])))
);

-- +goose StatementBegin
CREATE FUNCTION catalog.category_request_json(r catalog.product_category_requests) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('id',r.id,'requestId',r.request_id,'storeId',r.store_id,'nameAr',r.name_ar,
  'parentId',r.parent_id,'state',r.state,'categoryId',r.category_id,'note',r.note,'revision',r.revision::text);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.category_request_page(subject uuid, target_store bigint, after_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF (target_store IS NULL AND NOT catalog.shared_operator(subject)) OR
  (target_store IS NOT NULL AND NOT catalog.shared_store_access(subject,target_store)) THEN RETURN NULL; END IF;
 IF after_id IS NULL OR after_id<0 THEN RETURN '400'::jsonb; END IF;
 RETURN coalesce((SELECT jsonb_agg(catalog.category_request_json(r) ORDER BY r.id) FROM
  (SELECT * FROM catalog.product_category_requests WHERE id>after_id AND (target_store IS NULL OR store_id=target_store)
   ORDER BY id LIMIT 100) r),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.category_term(value text) RETURNS text
    LANGUAGE sql IMMUTABLE STRICT
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT btrim(regexp_replace(regexp_replace(translate(lower(value),'أإآٱـ','اااا'),
 '[ً-ْٰ]','','g'),'[[:space:][:punct:]،؛؟]+',' ','g'));
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.create_categorized_shared_product(subject uuid, request_key uuid, category bigint, product_title text, product_brand text, variant_label text, attrs jsonb, code text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE prior catalog.shared_product_creations%ROWTYPE; payload_value jsonb; result jsonb; assigned jsonb;
BEGIN
 IF NOT catalog.lock_category_operator(subject) THEN RETURN NULL; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000' OR category IS NULL OR category<1
 THEN RETURN '400'::jsonb; END IF;
 payload_value:=jsonb_build_object('category',category,'title',product_title,'brand',product_brand,
  'label',variant_label,'attributes',attrs,'gtin',code);
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.shared-product-create:'||request_key::text,0));
 SELECT * INTO prior FROM catalog.shared_product_creations WHERE request_id=request_key;
 IF FOUND THEN
  IF prior.actor<>subject OR prior.payload<>payload_value THEN RETURN '409'::jsonb; END IF;
  RETURN prior.receipt;
 END IF;
 PERFORM 1 FROM catalog.product_categories WHERE id=category AND active FOR SHARE;
 IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
 result:=catalog.save_shared_product(subject,0,0,product_title,product_brand,variant_label,attrs,code);
 IF jsonb_typeof(result)<>'object' OR result IS NULL THEN RETURN result; END IF;
 assigned:=catalog.assign_product_category(subject,(result->>'productId')::bigint,
  (result->>'revision')::bigint,category);
 IF jsonb_typeof(assigned)<>'object' OR assigned IS NULL THEN
  RAISE EXCEPTION 'Category assignment failed during product creation';
 END IF;
 result:=catalog.shared_variant_json((result->>'variantId')::bigint);
 INSERT INTO catalog.shared_product_creations(request_id,actor,payload,receipt)
 VALUES(request_key,subject,payload_value,result);
 RETURN result;
END;
$$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION catalog.create_measured_shared_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, unit text, price bigint, currency text, quantity integer, available boolean, kind text, base_amount bigint, available_base bigint, rate_minor bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE merchant bigint; prior record; result jsonb; stock uuid; suffix text;
BEGIN
 IF kind IS NULL OR kind NOT IN ('mass','volume','length')
 OR base_amount IS NULL OR base_amount NOT BETWEEN 1 AND 9007199254740991
 OR available_base IS NULL OR available_base NOT BETWEEN 0 AND 9007199254740991
 OR rate_minor IS NULL OR rate_minor NOT BETWEEN 0 AND 9007199254740991
 THEN RETURN '400'::jsonb; END IF;
 suffix:=CASE kind WHEN 'mass' THEN 'غ' WHEN 'volume' THEN 'مل' ELSE 'مم' END;
 IF unit IS DISTINCT FROM ('عبوة '||base_amount::text||' '||suffix)
 OR available_base % base_amount<>0 OR available_base/base_amount>2147483647
 OR catalog.measured_price_minor(rate_minor,base_amount) IS NULL
 OR quantity IS DISTINCT FROM (available_base/base_amount)::bigint
 OR price IS DISTINCT FROM catalog.measured_price_minor(rate_minor,base_amount)
 THEN RETURN '400'::jsonb; END IF;
 -- Match the existing creator's lock order and authorization.
 SELECT m.id INTO merchant FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE l.provider_subject=subject AND o.store_id=target_store FOR UPDATE OF m FOR SHARE OF o,l,g;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT i.stock_id,f.kind,f.base_amount INTO prior FROM catalog.store_items i
 LEFT JOIN inventory.fixed_sale_packs f ON f.stock_id=i.stock_id
 WHERE i.request_id=request_key AND i.store_id=target_store;
 IF FOUND AND (prior.kind IS DISTINCT FROM kind OR prior.base_amount IS DISTINCT FROM base_amount)
 THEN RETURN '409'::jsonb; END IF;
 result:=catalog.create_shared_catalogue_offer(subject,target_store,variant,request_key,unit,price,currency,quantity,available);
 IF jsonb_typeof(result)='object' AND prior.stock_id IS NULL THEN
  SELECT stock_id INTO STRICT stock FROM catalog.store_items WHERE id=(result->>'itemId')::bigint AND store_id=target_store;
  INSERT INTO inventory.fixed_sale_packs(stock_id,kind,base_amount) VALUES(stock,kind,base_amount);
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd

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
 RETURN catalog.create_shared_catalogue_offer_legacy(subject,target_store,variant,request_key,unit,price,currency,quantity,available);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.create_shared_catalogue_offer_legacy(subject uuid, target_store bigint, variant bigint, request_key uuid, unit text, price bigint, currency text, quantity integer, available boolean) RETURNS jsonb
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
 RETURN catalog.create_shared_offer_legacy(subject,target_store,target_item,request_key,expected,item_price,item_currency,item_available);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.create_shared_offer_legacy(subject uuid, target_store bigint, target_item bigint, request_key uuid, expected bigint, item_price bigint, item_currency text, item_available boolean) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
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
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.create_variable_sale_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, kind text, rate bigint, currency text, available_base integer, available boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE merchant bigint; prior uuid; prior_kind text; result jsonb; stock uuid;
BEGIN
 IF kind IS NULL OR kind NOT IN ('mass','volume','length') OR rate IS NULL OR rate NOT BETWEEN 0 AND 9007199254740991
  OR currency IS NULL OR currency !~ '^[A-Z]{3}$' OR available_base IS NULL OR available_base<0
  OR available IS NULL OR request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
 THEN RETURN '400'::jsonb; END IF;
 SELECT m.id INTO merchant FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE l.provider_subject=subject AND o.store_id=target_store FOR UPDATE OF m FOR SHARE OF o,l,g;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT i.stock_id,v.kind INTO prior,prior_kind FROM catalog.store_items i
 LEFT JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
 WHERE i.request_id=request_key AND i.store_id=target_store;
 IF FOUND AND prior_kind IS DISTINCT FROM kind THEN RETURN '409'::jsonb; END IF;
 IF prior IS NULL AND NOT catalog.lock_variant_category(target_store,variant) THEN RETURN '409'::jsonb; END IF;
 result:=catalog.create_shared_catalogue_offer_legacy(subject,target_store,variant,request_key,
  inventory.measured_base_unit(kind),rate,currency,available_base,available);
 IF jsonb_typeof(result)='object' AND prior IS NULL THEN
  SELECT stock_id INTO STRICT stock FROM catalog.store_items
   WHERE id=(result->>'itemId')::bigint AND store_id=target_store;
  INSERT INTO inventory.variable_sale_units(stock_id,kind,basis_base) VALUES(stock,kind,1000);
  INSERT INTO catalog.variable_offer_terms(item_id) VALUES((result->>'itemId')::bigint);
 END IF;
 RETURN result;
END;
$_$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION catalog.fixed_pack_comparison(stock uuid, price bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('kind',kind,'priceMinor',(price::numeric*1000/base_amount)::bigint)
 FROM inventory.fixed_sale_packs WHERE stock_id=stock
 AND mod(price::numeric*1000,base_amount)=0
 AND price::numeric*1000/base_amount BETWEEN 0 AND 9007199254740991;
$$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION catalog.link_shared_identity(subject uuid, target_store bigint, target_item bigint, variant bigint, expected bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE i catalog.store_items%ROWTYPE; p catalog.products%ROWTYPE; sku uuid; code text; shared_code text; product bigint;
BEGIN
 PERFORM 1 FROM merchants.store_owners o JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE l.provider_subject=subject AND o.store_id=target_store FOR SHARE OF o,m,l,g;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT v.product_id,v.gtin INTO product,shared_code FROM catalog.shared_variants v
 JOIN catalog.shared_products sp ON sp.id=v.product_id WHERE v.id=variant FOR SHARE OF v,sp;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.gtin:'||target_store::text,0));
 SELECT * INTO i FROM catalog.store_items WHERE id=target_item AND store_id=target_store FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 sku:=i.sku_id;
 SELECT pr.* INTO p FROM catalog.store_skus k JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
 JOIN catalog.products pr ON pr.id=v.product_id AND pr.store_id=v.store_id
 WHERE k.id=sku AND k.store_id=target_store FOR UPDATE OF pr;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF p.shared_variant_id=variant THEN RETURN jsonb_build_object('itemId',target_item); END IF;
 IF p.shared_variant_id IS NOT NULL OR expected IS NULL OR expected<>i.revision THEN RETURN '409'::jsonb; END IF;
 IF EXISTS(SELECT FROM catalog.products WHERE store_id=target_store AND shared_variant_id=variant)
 THEN RETURN '409'::jsonb; END IF;
 SELECT g.gtin INTO code FROM catalog.sku_gtins g WHERE g.sku_id=sku;
 IF code IS NOT NULL AND code IS DISTINCT FROM shared_code THEN RETURN '409'::jsonb; END IF;
 IF shared_code IS NOT NULL AND EXISTS(SELECT FROM catalog.effective_sku_gtins g
  WHERE g.store_id=target_store AND g.gtin=shared_code AND g.sku_id<>sku) THEN RETURN '409'::jsonb; END IF;
 INSERT INTO catalog.shared_catalogue_events(product_id,actor,action,details)
 VALUES(product,subject,'link_store_product',jsonb_build_object('storeId',target_store,'itemId',target_item,
  'variantId',variant,'previousTitle',p.title,'previousGtin',code));
 DELETE FROM catalog.sku_gtins WHERE sku_id=sku;
 UPDATE catalog.products SET title=NULL,shared_variant_id=variant WHERE id=p.id;
 UPDATE catalog.store_items SET revision=revision+1 WHERE sku_id=sku AND store_id=target_store;
 RETURN jsonb_build_object('itemId',target_item);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.list_bundle_recipes(subject uuid, target_store bigint, after_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF NOT catalog.bundle_owner(subject,target_store) THEN RETURN '404'::jsonb; END IF;
 RETURN coalesce((SELECT jsonb_agg(catalog.bundle_recipe_json(r.id) ORDER BY r.id)
  FROM (SELECT id FROM catalog.bundle_recipes WHERE store_id=target_store AND (after_id IS NULL OR id>after_id)
   ORDER BY id LIMIT 50) r),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.lock_category_operator(subject uuid) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 PERFORM o.id FROM operators.operators o JOIN identity.identity_links l ON l.person_id=o.person_id
 WHERE l.provider_subject=subject AND o.state='active' FOR SHARE OF o,l;
 RETURN FOUND;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.lock_variant_category(target_store bigint, variant bigint) RETURNS boolean
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 PERFORM 1 FROM catalog.shared_variants v JOIN catalog.shared_products p ON p.id=v.product_id
  JOIN catalog.product_categories c ON c.id=p.category_id AND c.active
  WHERE v.id=variant AND (p.scope_store_id IS NULL OR p.scope_store_id=target_store) FOR SHARE OF p,c;
 RETURN FOUND;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.manage_product_category(subject uuid, action text, target bigint, request_key uuid, expected bigint, payload jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE c catalog.product_categories%ROWTYPE; old catalog.product_category_creations%ROWTYPE;
 ar text; en text; alias_values text[]; terms text[]; term text; enabled boolean; previous jsonb; parent bigint; position_value integer; icon_value text;
BEGIN
 IF NOT catalog.lock_category_operator(subject) THEN RETURN NULL; END IF;
 IF action NOT IN ('create','update') OR payload IS NULL OR jsonb_typeof(payload)<>'object'
 OR NOT payload ?& ARRAY['nameAr','nameEn','aliases','active','parentId','sortOrder','icon']
 OR payload-ARRAY['nameAr','nameEn','aliases','active','parentId','sortOrder','icon']<>'{}'::jsonb
 OR jsonb_typeof(payload->'nameAr')<>'string' OR jsonb_typeof(payload->'nameEn')<>'string'
 OR jsonb_typeof(payload->'aliases')<>'array' OR jsonb_typeof(payload->'active')<>'boolean'
 OR jsonb_typeof(payload->'parentId') NOT IN ('null','number')
 OR coalesce(payload->>'parentId','1') !~ '^[1-9][0-9]{0,15}$'
 OR jsonb_typeof(payload->'sortOrder')<>'number' OR (payload->>'sortOrder') !~ '^[0-9]{1,5}$'
 OR jsonb_typeof(payload->'icon')<>'string' OR ((payload->>'icon') NOT IN ('grid','shopping-bag','shopping-cart','coffee','heart','smartphone','home','droplet','book','package','briefcase','gift','truck','map','plus-circle','sun','monitor','shirt','star','tool','layers','music','camera','tag') AND (payload->>'icon') !~ '^image:[0-9a-f]{64}$')
 THEN RETURN '400'::jsonb; END IF;
 parent:=(payload->>'parentId')::bigint; position_value:=(payload->>'sortOrder')::integer; icon_value:=payload->>'icon';
 IF icon_value LIKE 'image:%' AND NOT EXISTS(SELECT FROM content.category_icons WHERE digest=substring(icon_value from 7)) THEN RETURN '400'::jsonb; END IF;
 IF parent>9007199254740991 OR position_value>10000 THEN RETURN '400'::jsonb; END IF;
 ar:=payload->>'nameAr'; en:=payload->>'nameEn'; enabled:=(payload->>'active')::boolean;
 IF char_length(ar) NOT BETWEEN 1 AND 120 OR char_length(en)>120 OR ar<>btrim(ar) OR en<>btrim(en)
 OR ar ~ '[[:cntrl:]]' OR en ~ '[[:cntrl:]]' OR catalog.category_term(ar)=''
 OR (en<>'' AND catalog.category_term(en)='') OR jsonb_array_length(payload->'aliases')>8
 THEN RETURN '400'::jsonb; END IF;
 IF EXISTS(SELECT FROM jsonb_array_elements(payload->'aliases') x WHERE jsonb_typeof(x)<>'string'
 OR char_length(x#>>'{}') NOT BETWEEN 3 AND 80 OR x#>>'{}'<>btrim(x#>>'{}')
 OR x#>>'{}' ~ '[[:cntrl:]]' OR catalog.category_term(x#>>'{}')='') THEN RETURN '400'::jsonb; END IF;
 SELECT coalesce(array_agg(x#>>'{}' ORDER BY ord),'{}') INTO alias_values
 FROM jsonb_array_elements(payload->'aliases') WITH ORDINALITY a(x,ord);
 SELECT array_agg(catalog.category_term(x)) INTO terms FROM unnest(ARRAY[ar]||
 CASE WHEN en='' THEN '{}'::text[] ELSE ARRAY[en] END||alias_values) x;
 IF cardinality(terms)<>(SELECT count(DISTINCT x) FROM unnest(terms) x) THEN RETURN '400'::jsonb; END IF;
 -- Serialize edits to the term index and creation receipts.
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.product-categories',0));
 IF parent IS NOT NULL THEN
  IF NOT EXISTS(SELECT FROM catalog.product_categories WHERE id=parent AND active) THEN RETURN '409'::jsonb; END IF;
  IF action='update' AND EXISTS(
   WITH RECURSIVE ancestors AS (
    SELECT id,parent_id FROM catalog.product_categories WHERE id=parent
    UNION ALL SELECT node.id,node.parent_id FROM catalog.product_categories node JOIN ancestors a ON node.id=a.parent_id
   ) SELECT FROM ancestors WHERE id=target
  ) THEN RETURN '409'::jsonb; END IF;
 END IF;
 IF action='update' AND NOT enabled AND EXISTS(SELECT FROM catalog.product_categories WHERE parent_id=target AND active)
 THEN RETURN '409'::jsonb; END IF;
 IF action='create' THEN
  IF target<>0 OR request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000' OR NOT enabled
  THEN RETURN '400'::jsonb; END IF;
  SELECT * INTO old FROM catalog.product_category_creations WHERE request_id=request_key;
  IF FOUND THEN
   IF old.actor<>subject OR old.payload<>payload THEN RETURN '409'::jsonb; END IF;
   RETURN old.receipt;
  END IF;
  IF (SELECT count(*) FROM catalog.product_categories)>=1000 THEN RETURN '409'::jsonb; END IF;
  IF EXISTS(SELECT FROM catalog.product_category_terms WHERE product_category_terms.term=ANY(terms))
  THEN RETURN '409'::jsonb; END IF;
  INSERT INTO catalog.product_categories(name_ar,name_en,aliases,active,parent_id,sort_order,icon) VALUES(ar,en,alias_values,true,parent,position_value,icon_value) RETURNING * INTO c;
 ELSE
  SELECT * INTO c FROM catalog.product_categories WHERE id=target FOR UPDATE;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  IF expected IS NULL OR c.revision<>expected THEN RETURN '409'::jsonb; END IF;
  IF (c.name_ar,c.name_en,c.aliases,c.active,c.parent_id,c.sort_order,c.icon) IS NOT DISTINCT FROM (ar,en,alias_values,enabled,parent,position_value,icon_value) THEN RETURN catalog.category_json(c); END IF;
  IF EXISTS(SELECT FROM catalog.product_category_terms t WHERE t.term=ANY(terms) AND t.category_id<>target)
  THEN RETURN '409'::jsonb; END IF;
  previous:=catalog.category_json(c);
  UPDATE catalog.product_categories SET name_ar=ar,name_en=en,aliases=alias_values,active=enabled,parent_id=parent,sort_order=position_value,icon=icon_value,revision=revision+1
   WHERE id=target RETURNING * INTO c;
  DELETE FROM catalog.product_category_terms WHERE category_id=target;
 END IF;
 FOREACH term IN ARRAY terms LOOP
  INSERT INTO catalog.product_category_terms(term,category_id) VALUES(term,c.id);
 END LOOP;
 INSERT INTO catalog.product_category_events(category_id,actor,previous,current_value)
 VALUES(c.id,subject,previous,catalog.category_json(c));
 IF action='create' THEN
  INSERT INTO catalog.product_category_creations VALUES(request_key,subject,payload,catalog.category_json(c));
 END IF;
 RETURN catalog.category_json(c);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.marketplace_barcode_offers(code text, after_id bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(offer ORDER BY (offer->>'id')::bigint),'[]'::jsonb)
 FROM (
   SELECT entry.offer
   FROM (
     SELECT DISTINCT g.store_id
     FROM catalog.effective_sku_gtins g
     JOIN merchants.published_stores store ON store.id=g.store_id
     WHERE g.gtin=code AND catalog.valid_gtin(code)
   ) matched
   CROSS JOIN LATERAL jsonb_array_elements(catalog.public_gtin_catalogue(matched.store_id,code,true)) entry(offer)
   WHERE (entry.offer->>'id')::bigint>after_id
   ORDER BY (entry.offer->>'id')::bigint LIMIT 24
 ) page;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.marketplace_basket_comparison(source_store bigint, wanted bigint[], after_store bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE review jsonb; store jsonb; line jsonb; original jsonb; offer jsonb;
 result jsonb:='[]'::jsonb; items jsonb; valid boolean;
BEGIN
 review:=catalog.marketplace_basket_review(source_store,wanted,after_store);
 IF jsonb_typeof(review)<>'object' THEN RETURN review; END IF;
 IF jsonb_array_length(review->'unidentifiedSourceIds')>0 THEN RETURN '409'::jsonb; END IF;
 FOR store IN SELECT value FROM jsonb_array_elements(review->'matches') LOOP
  items:='[]'::jsonb; valid:=true;
  FOR line IN SELECT value FROM jsonb_array_elements(store->'items') LOOP
   IF line->>'status'<>'matched' THEN valid:=false; EXIT; END IF;
   offer:=line->'offer';
   SELECT value INTO original FROM jsonb_array_elements(review->'source')
    WHERE value->>'id'=line->>'sourceId';
   IF offer->>'unit' IS DISTINCT FROM original->>'unit' OR
      offer->>'currency' IS DISTINCT FROM original->>'currency' THEN valid:=false; EXIT; END IF;
   items:=items||jsonb_build_array(jsonb_build_object('sourceId',line->'sourceId','offer',offer));
  END LOOP;
  IF valid THEN
   SELECT coalesce(jsonb_agg(value ORDER BY (value->>'sourceId')::bigint),'[]'::jsonb)
    INTO items FROM jsonb_array_elements(items);
   result:=result||jsonb_build_array(jsonb_build_object('storeId',store->'storeId',
    'storeName',store->'storeName','items',items));
  END IF;
 END LOOP;
 RETURN jsonb_build_object('source',review->'source','matches',result,'nextAfter',review->'nextAfter');
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.marketplace_basket_review(source_store bigint, wanted bigint[], after_store bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE source_offers jsonb; codes jsonb; unidentified jsonb; candidate bigint; last_store bigint;
 scanned integer:=0; more boolean:=false; result jsonb:='[]'::jsonb; lines jsonb;
 source_id bigint; source_code text; target record; offer jsonb; selected_offer jsonb;
 matches integer; target_codes integer; state text; candidate_name text;
BEGIN
 IF source_store IS NULL OR source_store<1 OR after_store IS NULL OR after_store<0 OR
    wanted IS NULL OR cardinality(wanted) NOT BETWEEN 1 AND 50 OR
    EXISTS(SELECT FROM unnest(wanted) id WHERE id IS NULL OR id<1 OR id>9007199254740991) OR
    (SELECT count(DISTINCT id) FROM unnest(wanted) id)<>cardinality(wanted)
 THEN RETURN '400'::jsonb; END IF;
 IF NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=source_store) THEN RETURN '404'::jsonb; END IF;
 source_offers:=catalog.public_catalogue_lookup(source_store,wanted);
 IF jsonb_array_length(source_offers)<>cardinality(wanted) OR EXISTS(
  SELECT FROM catalog.store_items i JOIN inventory.fixed_sale_packs p ON p.stock_id=i.stock_id
  WHERE i.store_id=source_store AND i.id=ANY(wanted)) THEN RETURN '409'::jsonb; END IF;
 -- A source is matchable only with one GTIN, unique within the requested basket.
 WITH identities AS (
  SELECT i.id,min(g.gtin) AS code,count(DISTINCT g.gtin) AS n
  FROM catalog.store_items i LEFT JOIN catalog.effective_sku_gtins g
   ON g.sku_id=i.sku_id AND g.store_id=i.store_id
  WHERE i.store_id=source_store AND i.id=ANY(wanted) GROUP BY i.id
 ), unique_codes AS (
  SELECT i.code FROM identities i WHERE i.n=1 GROUP BY i.code HAVING count(*)=1
 )
 SELECT coalesce(jsonb_object_agg(i.id::text,i.code),'{}'::jsonb) INTO codes
 FROM identities i JOIN unique_codes u ON u.code=i.code WHERE i.n=1;
 SELECT coalesce(jsonb_agg(id ORDER BY id),'[]'::jsonb) INTO unidentified
 FROM unnest(wanted) id WHERE NOT codes ? id::text;

 -- Cursor candidates must have a public, saleable, participating offer.
 FOR candidate IN
  SELECT DISTINCT g.store_id FROM catalog.effective_sku_gtins g
  JOIN merchants.published_stores s ON s.id=g.store_id
  JOIN catalog.store_items i ON i.sku_id=g.sku_id AND i.store_id=g.store_id
  WHERE g.store_id<>source_store AND g.store_id>after_store
   AND g.gtin IN (SELECT value FROM jsonb_each_text(codes))
   AND NOT EXISTS(SELECT FROM inventory.fixed_sale_packs p WHERE p.stock_id=i.stock_id)
   AND jsonb_array_length(catalog.public_catalogue_lookup(g.store_id,ARRAY[i.id]))=1
  ORDER BY g.store_id LIMIT 25
 LOOP
  IF scanned=24 THEN more:=true; EXIT; END IF;
  scanned:=scanned+1; last_store:=candidate; lines:='[]'::jsonb;
  FOREACH source_id IN ARRAY wanted LOOP
   source_code:=codes->>source_id::text; selected_offer:=NULL; matches:=0; target_codes:=0;
   IF source_code IS NOT NULL THEN
    FOR target IN
     SELECT DISTINCT i.id,i.sku_id FROM catalog.store_items i
     JOIN catalog.effective_sku_gtins g ON g.sku_id=i.sku_id AND g.store_id=i.store_id
     WHERE i.store_id=candidate AND g.gtin=source_code
      AND NOT EXISTS(SELECT FROM inventory.fixed_sale_packs p WHERE p.stock_id=i.stock_id)
    LOOP
     offer:=catalog.public_catalogue_lookup(candidate,ARRAY[target.id])->0;
     IF offer IS NULL THEN CONTINUE; END IF;
     matches:=matches+1; selected_offer:=offer;
     SELECT count(DISTINCT g.gtin) INTO target_codes FROM catalog.effective_sku_gtins g
      WHERE g.sku_id=target.sku_id AND g.store_id=candidate;
     IF matches>1 OR target_codes<>1 THEN EXIT; END IF;
    END LOOP;
   END IF;
   state:=CASE WHEN source_code IS NULL THEN 'unidentified' WHEN matches=0 THEN 'missing'
               WHEN matches>1 OR target_codes<>1 THEN 'ambiguous' ELSE 'matched' END;
   IF state<>'matched' THEN selected_offer:=NULL; END IF;
   lines:=lines||jsonb_build_array(jsonb_build_object('sourceId',source_id,'status',state,'offer',selected_offer));
  END LOOP;
  SELECT s.name INTO candidate_name FROM merchants.published_stores s WHERE s.id=candidate;
  result:=result||jsonb_build_array(jsonb_build_object('storeId',candidate,'storeName',candidate_name,'items',lines));
 END LOOP;
 RETURN jsonb_build_object('source',source_offers,'unidentifiedSourceIds',unidentified,
  'matches',result,'nextAfter',CASE WHEN more THEN last_store ELSE NULL END);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.marketplace_category_offers(category bigint, page_offset bigint) RETURNS jsonb
    LANGUAGE sql STABLE STRICT SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 WITH RECURSIVE subtree AS (
  SELECT id FROM catalog.product_categories WHERE id=category AND active
  UNION ALL SELECT c.id FROM catalog.product_categories c JOIN subtree t ON c.parent_id=t.id WHERE c.active
 ), matches AS MATERIALIZED (
  SELECT i.id,i.store_id FROM merchants.published_stores store
  JOIN catalog.store_items i ON i.store_id=store.id AND i.available
  JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
  JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
  JOIN catalog.products p ON p.id=v.product_id AND p.store_id=v.store_id
  JOIN catalog.shared_variants sv ON sv.id=p.shared_variant_id
  JOIN catalog.shared_products sp ON sp.id=sv.product_id JOIN subtree t ON t.id=sp.category_id
  WHERE page_offset BETWEEN 0 AND 1000
    AND NOT EXISTS(SELECT FROM inventory.variable_sale_units m WHERE m.stock_id=i.stock_id)
 ), entries AS (
  SELECT x.id,x.store_id,entry.offer FROM matches x
  CROSS JOIN LATERAL jsonb_array_elements(catalog.public_catalogue_selection(x.store_id,0,ARRAY[x.id])) entry(offer)
  ORDER BY x.id LIMIT 24 OFFSET greatest(0,least(page_offset,1000))
 )
 SELECT coalesce(jsonb_agg(offer ORDER BY id),'[]'::jsonb) FROM entries;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.marketplace_public_offers() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(entry.offer ORDER BY (entry.offer->>'id')::bigint),'[]'::jsonb)
 FROM (
  SELECT store.id FROM merchants.published_stores store ORDER BY store.id LIMIT 100
 ) s
 CROSS JOIN LATERAL jsonb_array_elements(catalog.public_catalogue_with_pickup(s.id)) entry(offer);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.marketplace_search_offers(query text, page_offset bigint) RETURNS jsonb
    LANGUAGE sql STABLE STRICT SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 WITH matches AS MATERIALIZED (
  SELECT i.id,i.store_id,score.rank
  FROM catalog.public_offer_search_query(query) q
  JOIN merchants.published_stores store ON q.needle<>''
  JOIN catalog.store_items i ON i.store_id=store.id AND i.available
  JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
  JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
  JOIN catalog.effective_products p ON p.id=v.product_id AND p.store_id=v.store_id
  CROSS JOIN LATERAL catalog.offer_search_score(i.id,p.title,i.unit,
                         catalog.public_offer_category(p.shared_variant_id),q.needle,q.terms) score(rank)
  WHERE score.rank IS NOT NULL AND NOT EXISTS (
   SELECT FROM inventory.variable_sale_units measured WHERE measured.stock_id=i.stock_id)
 )
 SELECT coalesce(jsonb_agg(page.offer ORDER BY page.rank DESC,page.id),'[]'::jsonb)
 FROM (
  SELECT entry.offer,m.rank,m.id FROM matches m
  CROSS JOIN LATERAL jsonb_array_elements(catalog.public_catalogue_selection(m.store_id,0,ARRAY[m.id])) entry(offer)
  ORDER BY m.rank DESC,m.id LIMIT 24 OFFSET page_offset
 ) page;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.marketplace_variable_barcode_offers(code text, after_id bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(page.offer ORDER BY page.id),'[]'::jsonb)
 FROM (SELECT i.id,catalog.public_variable_offer(i.store_id,i.id) AS offer
  FROM catalog.effective_sku_gtins g
  JOIN merchants.published_stores store ON store.id=g.store_id
  JOIN catalog.store_items i ON i.store_id=g.store_id AND i.sku_id=g.sku_id
  JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
  WHERE g.gtin=code AND catalog.valid_gtin(code) AND i.id>after_id
    AND catalog.public_variable_offer(i.store_id,i.id) IS NOT NULL
  ORDER BY i.id LIMIT 24) page;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.measured_price_minor(rate_minor bigint, base_amount bigint) RETURNS bigint
    LANGUAGE sql IMMUTABLE STRICT
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT CASE WHEN rate_minor BETWEEN 0 AND 9007199254740991
  AND base_amount BETWEEN 0 AND 9007199254740991
  AND mod(rate_minor::numeric*base_amount,1000)=0
  AND rate_minor::numeric*base_amount/1000 BETWEEN 0 AND 9007199254740991
 THEN (rate_minor::numeric*base_amount/1000)::bigint END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.offer_import_job(subject uuid, target_store bigint, action text, request_key uuid, commands jsonb, expected integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE job catalog.offer_import_jobs%ROWTYPE; command jsonb; receipt jsonb; target jsonb; updated bigint;
BEGIN
 IF NOT catalog.shared_store_access(subject,target_store) THEN RETURN NULL; END IF;
 IF action<>'read' THEN
  PERFORM m.id FROM merchants.store_owners o JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
   JOIN identity.identity_links l ON l.person_id=m.person_id JOIN identity.store_access_grants g
   ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
   WHERE l.provider_subject=subject AND o.store_id=target_store FOR UPDATE OF m FOR SHARE OF o,l,g;
  IF NOT FOUND THEN RETURN NULL; END IF;
 END IF;
 IF action='read' THEN
  SELECT * INTO job FROM catalog.offer_import_jobs WHERE store_id=target_store AND closed_at IS NULL;
  IF NOT FOUND THEN RETURN '[]'::jsonb; END IF;
  RETURN jsonb_build_array(jsonb_build_object('requestId',job.id,'commands',job.commands,'next',job.next_index,
   'rejection',job.rejection,'closed',false));
 END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid THEN RETURN '400'::jsonb; END IF;
 IF action='create' THEN
  IF NOT catalog.valid_offer_import_commands(commands) THEN RETURN '400'::jsonb; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('catalog.offer-import:'||target_store::text,0));
  IF NOT catalog.shared_store_access(subject,target_store) THEN RETURN NULL; END IF;
  SELECT * INTO job FROM catalog.offer_import_jobs WHERE id=request_key AND store_id=target_store FOR UPDATE;
  IF FOUND THEN
   IF job.commands<>commands THEN RETURN '409'::jsonb; END IF;
  ELSE
   IF EXISTS(SELECT FROM catalog.offer_import_jobs WHERE store_id=target_store AND closed_at IS NULL) THEN RETURN '409'::jsonb; END IF;
   INSERT INTO catalog.offer_import_jobs(id,store_id,created_by,commands)
    VALUES(request_key,target_store,subject,commands) ON CONFLICT(id) DO NOTHING RETURNING * INTO job;
   IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  END IF;
 ELSIF action IN ('advance','close') THEN
  SELECT * INTO job FROM catalog.offer_import_jobs WHERE id=request_key AND store_id=target_store FOR UPDATE;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  IF NOT catalog.shared_store_access(subject,target_store) THEN RETURN NULL; END IF;
  IF expected IS NULL OR expected<0 OR expected>jsonb_array_length(job.commands) THEN RETURN '400'::jsonb; END IF;
  IF action='close' THEN
   IF expected<>job.next_index THEN RETURN '409'::jsonb; END IF;
   IF job.closed_at IS NULL THEN
    UPDATE catalog.offer_import_jobs SET closed_at=now() WHERE id=job.id RETURNING * INTO job;
   END IF;
  ELSE
   IF job.closed_at IS NOT NULL THEN RETURN '409'::jsonb; END IF;
   IF expected>job.next_index THEN RETURN '409'::jsonb; END IF;
   IF expected=job.next_index AND expected<jsonb_array_length(job.commands) THEN
    command:=job.commands->expected->'input';
    target:=job.commands->expected->'update';
    IF target IS NULL THEN
     IF command ? 'measurement' THEN
      receipt:=catalog.create_measured_shared_offer(subject,target_store,(command->>'variantId')::bigint,
       (command->>'requestId')::uuid,command->>'unit',(command->>'priceMinor')::bigint,
       command->>'currency',(command->>'stockQty')::integer,(command->>'available')::boolean,
       command->'measurement'->>'kind',(command->'measurement'->>'baseAmount')::bigint,
       (command->'measurement'->>'availableBase')::bigint,(command->'measurement'->>'rateMinor')::bigint);
     ELSE
     receipt:=catalog.create_shared_catalogue_offer(subject,target_store,(command->>'variantId')::bigint,
      (command->>'requestId')::uuid,command->>'unit',(command->>'priceMinor')::bigint,
      command->>'currency',(command->>'stockQty')::integer,(command->>'available')::boolean);
     END IF;
    ELSE
     IF NOT EXISTS(SELECT FROM catalog.owner_items WHERE provider_subject=subject AND store_id=target_store
      AND id=(target->>'itemId')::bigint AND shared_variant_id=(command->>'variantId')::bigint) THEN
      receipt:='404'::jsonb;
     ELSE
      updated:=catalog.update_item(subject,target_store,(target->>'itemId')::bigint,(target->>'revision')::bigint,
       target->>'title',command->>'unit',(command->>'priceMinor')::bigint,command->>'currency',
       (command->>'stockQty')::integer,(command->>'available')::boolean);
      IF updated=0 THEN receipt:='404'::jsonb;
      ELSIF updated<0 THEN receipt:='409'::jsonb;
      ELSE receipt:=jsonb_build_object('revision',updated::text); END IF;
     END IF;
    END IF;
    IF receipt IS NULL THEN RETURN NULL; END IF;
    IF jsonb_typeof(receipt)='number' AND receipt::text IN ('400','404','409') THEN
     UPDATE catalog.offer_import_jobs SET rejection=receipt::text::integer WHERE id=job.id RETURNING * INTO job;
    ELSIF jsonb_typeof(receipt)='object' THEN
     UPDATE catalog.offer_import_jobs SET next_index=next_index+1,rejection=NULL WHERE id=job.id RETURNING * INTO job;
    ELSE RAISE EXCEPTION 'unexpected catalogue receipt'; END IF;
   END IF;
  END IF;
 ELSE RETURN '400'::jsonb;
 END IF;
 RETURN jsonb_build_object('requestId',job.id,'commands',job.commands,'next',job.next_index,
  'rejection',job.rejection,'closed',job.closed_at IS NOT NULL);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.offer_search_score(item_id bigint, title text, unit text, category jsonb, needle text, terms text[]) RETURNS integer
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT CASE
  WHEN needle='' THEN NULL
  WHEN item_id::text=needle THEN 4
  WHEN EXISTS(SELECT FROM unnest(terms) term WHERE strpos(fields.title,term)=0
     AND strpos(fields.unit,term)=0 AND strpos(fields.category,term)=0) THEN NULL
  WHEN fields.title=needle THEN 3
  WHEN starts_with(fields.title,needle) THEN 2
  WHEN strpos(fields.title,needle)>0 THEN 1
  ELSE 0 END
 FROM (SELECT catalog.offer_search_text(title) AS title,catalog.offer_search_text(unit) AS unit,
   catalog.offer_search_text(concat_ws(' ',category->>'nameAr',category->>'nameEn',
      (SELECT string_agg(alias,' ') FROM jsonb_array_elements_text(category->'aliases') alias))) AS category) fields;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.offer_search_text(value text) RETURNS text
    LANGUAGE sql IMMUTABLE STRICT
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT lower(translate(normalize(value,NFC),
    'أإآٱ٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹ـًٌٍَُِّْٰ',
    'اااا01234567890123456789') COLLATE pg_catalog.pg_unicode_fast);
$$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION catalog.operator_link_shared_identity(subject uuid, target_store bigint, target_item bigint, variant bigint, expected bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE i catalog.store_items%ROWTYPE; p catalog.products%ROWTYPE; sku uuid; code text; shared_code text; product bigint;
BEGIN
 IF NOT catalog.shared_operator(subject) THEN RETURN NULL; END IF;
 SELECT v.product_id,v.gtin INTO product,shared_code FROM catalog.shared_variants v
 JOIN catalog.shared_products sp ON sp.id=v.product_id WHERE v.id=variant AND (sp.scope_store_id IS NULL OR sp.scope_store_id=target_store) FOR SHARE OF v,sp;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.gtin:'||target_store::text,0));
 SELECT * INTO i FROM catalog.store_items WHERE id=target_item AND store_id=target_store FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 sku:=i.sku_id;
 SELECT pr.* INTO p FROM catalog.store_skus k JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
 JOIN catalog.products pr ON pr.id=v.product_id AND pr.store_id=v.store_id
 WHERE k.id=sku AND k.store_id=target_store FOR UPDATE OF pr;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF p.shared_variant_id=variant THEN RETURN jsonb_build_object('itemId',target_item); END IF;
 IF p.shared_variant_id IS NOT NULL OR expected IS NULL OR expected<>i.revision THEN RETURN '409'::jsonb; END IF;
 IF EXISTS(SELECT FROM catalog.products WHERE store_id=target_store AND shared_variant_id=variant)
 THEN RETURN '409'::jsonb; END IF;
 SELECT g.gtin INTO code FROM catalog.sku_gtins g WHERE g.sku_id=sku;
 IF code IS NOT NULL AND code IS DISTINCT FROM shared_code THEN RETURN '409'::jsonb; END IF;
 IF shared_code IS NOT NULL AND EXISTS(SELECT FROM catalog.effective_sku_gtins g
  WHERE g.store_id=target_store AND g.gtin=shared_code AND g.sku_id<>sku) THEN RETURN '409'::jsonb; END IF;
 INSERT INTO catalog.shared_catalogue_events(product_id,actor,action,details)
 VALUES(product,subject,'link_store_product',jsonb_build_object('storeId',target_store,'itemId',target_item,
  'variantId',variant,'previousTitle',p.title,'previousGtin',code));
 DELETE FROM catalog.sku_gtins WHERE sku_id=sku;
 UPDATE catalog.products SET title=NULL,shared_variant_id=variant WHERE id=p.id;
 UPDATE catalog.store_items SET revision=revision+1 WHERE sku_id=sku AND store_id=target_store;
 RETURN jsonb_build_object('itemId',target_item);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION catalog.owner_gtin(subject uuid, target_store bigint, target_item bigint) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(g.gtin,'') FROM catalog.owner_items o
 JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
 LEFT JOIN catalog.effective_sku_gtins g ON g.sku_id=i.sku_id
 WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id=target_item;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.owner_gtin_items(subject uuid, target_store bigint, code text) RETURNS TABLE(item_id bigint)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT o.id FROM catalog.owner_items o JOIN catalog.store_items i ON i.id=o.id
 JOIN catalog.effective_sku_gtins g ON g.sku_id=i.sku_id AND g.store_id=o.store_id
 WHERE o.provider_subject=subject AND o.store_id=target_store AND g.gtin=code ORDER BY o.id;
$$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION catalog.owner_variable_offer(subject uuid, target_store bigint, target_item bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('storeId',o.store_id,'itemId',o.id,'title',o.title,'kind',v.kind,
  'baseUnit',inventory.measured_base_unit(v.kind),'basisBase',v.basis_base,
  'rateMinor',o.price_minor,'currency',o.currency,'revision',terms.revision::text,
  'availableBase',greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty),
  'centralAvailableBase',inventory.saleable_lot_qty(s.id,s.available_qty),
  'pickupStock',coalesce(b.balances,'[]'::jsonb),'stockId',s.id,'available',o.available)
 FROM catalog.owner_items_all o JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
 JOIN inventory.stock s ON s.id=i.stock_id JOIN inventory.variable_sale_units v ON v.stock_id=s.id
 JOIN catalog.variable_offer_terms terms ON terms.item_id=i.id
 CROSS JOIN LATERAL (
  SELECT max(inventory.saleable_lot_qty(located.id,located.available_qty)) AS max_qty,
   jsonb_agg(jsonb_build_object('branchId',located.branch_id,
     'availableBase',inventory.saleable_lot_qty(located.id,located.available_qty)) ORDER BY located.branch_id) AS balances
  FROM inventory.stock located JOIN merchants.available_pickup_branches pub
   ON pub.store_id=located.branch_store_id AND pub.id=located.branch_id
  JOIN merchants.store_availability a ON a.store_id=pub.store_id AND a.pickup_enabled
  WHERE located.parent_stock_id=s.id AND inventory.saleable_lot_qty(located.id,located.available_qty)>0
 ) b
 WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id=target_item;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.owner_variable_offers(subject uuid, target_store bigint, after_id bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(page.offer ORDER BY page.id),'[]'::jsonb)
 FROM (SELECT o.id,catalog.owner_variable_offer(subject,target_store,o.id) AS offer
  FROM catalog.owner_items_all o JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
  JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
  WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id>after_id
  ORDER BY o.id LIMIT 24) page;
$$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION catalog.product_category_page(subject uuid, after_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF NOT catalog.shared_operator(subject) THEN RETURN NULL; END IF;
 IF after_id IS NULL OR after_id<0 THEN RETURN '400'::jsonb; END IF;
 RETURN coalesce((SELECT jsonb_agg(catalog.category_json(c) ORDER BY c.id)
 FROM (SELECT * FROM catalog.product_categories WHERE id>after_id ORDER BY id LIMIT 100) c),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.promotion_snapshot(product bigint) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('variants',coalesce(jsonb_agg(catalog.shared_variant_json(v.id) ORDER BY v.id),'[]'::jsonb),
  'images',coalesce(jsonb_agg(jsonb_build_object('id',v.id,'digest',i.digest) ORDER BY v.id),'[]'::jsonb))
 FROM catalog.shared_variants v LEFT JOIN catalog.shared_variant_images i ON i.variant_id=v.id WHERE v.product_id=product;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.proposal_candidates(subject uuid, target bigint, term text, after_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE p catalog.catalogue_proposals%ROWTYPE; result jsonb;
BEGIN
 IF NOT catalog.shared_operator(subject) THEN RETURN NULL; END IF;
 SELECT * INTO p FROM catalog.catalogue_proposals WHERE id=target;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF term IS NULL OR char_length(term)>120 OR after_id IS NULL OR after_id<0 THEN RETURN '400'::jsonb; END IF;
 SELECT coalesce(jsonb_agg(catalog.shared_variant_json(x.id) ORDER BY x.id),'[]'::jsonb) INTO result
 FROM (SELECT v.id FROM catalog.shared_variants v JOIN catalog.shared_products sp ON sp.id=v.product_id
 WHERE sp.scope_store_id IS NOT DISTINCT FROM CASE WHEN p.scope='store' THEN p.store_id ELSE NULL END
 AND v.id>after_id AND (term='' OR strpos(lower(sp.title||' '||sp.brand||' '||v.label),lower(term))>0 OR v.gtin=term)
 ORDER BY v.id LIMIT 50) x;
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.proposal_json(target bigint) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('id',p.id,'storeId',p.store_id,'storeName',s.name,'scope',p.scope,'title',p.title,
 'brand',p.brand,'label',p.label,'attributes',p.attributes,'gtin',p.gtin,'state',p.state,'note',p.note,
 'categoryId',coalesce(p.category_id,(SELECT category_id FROM catalog.shared_products WHERE id=p.promotion_product_id)),
 'promotionVariants',p.promotion_snapshot->'variants',
 'promotionImages',CASE WHEN p.promotion_snapshot IS NULL THEN NULL ELSE
  (SELECT coalesce(jsonb_agg(jsonb_build_object('variantId',(im->>'id')::bigint,
    'digest',coalesce(im->>'digest','')) ORDER BY ord),'[]'::jsonb)
   FROM jsonb_array_elements(p.promotion_snapshot->'images') WITH ORDINALITY AS images(im,ord)) END,
 'variant',CASE WHEN p.variant_id IS NULL THEN NULL ELSE catalog.shared_variant_json(p.variant_id) END)
 FROM catalog.catalogue_proposals p JOIN merchants.stores s ON s.id=p.store_id WHERE p.id=target;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.proposal_page(subject uuid, target_store bigint, after_id bigint, pending_only boolean DEFAULT false) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
 IF (target_store IS NULL AND NOT catalog.shared_operator(subject)) OR
 (target_store IS NOT NULL AND NOT catalog.shared_store_access(subject,target_store)) THEN RETURN NULL; END IF;
 IF after_id IS NULL OR after_id<0 THEN RETURN '400'::jsonb; END IF;
 SELECT coalesce(jsonb_agg(catalog.proposal_json(x.id) ORDER BY x.id),'[]'::jsonb) INTO result
 FROM (SELECT id FROM catalog.catalogue_proposals WHERE id>after_id AND (target_store IS NULL OR store_id=target_store) AND (NOT pending_only OR state='pending')
 ORDER BY id LIMIT 50) x;
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.public_bundle_recipe(target uuid, target_store bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb; capacity bigint; n integer; currencies integer; total numeric;
BEGIN
 IF NOT EXISTS(SELECT FROM merchants.direct_stores WHERE id=target_store) THEN RETURN NULL; END IF;
 IF NOT EXISTS(SELECT FROM catalog.bundle_recipes r JOIN catalog.bundle_publications b ON b.recipe_id=r.id
  WHERE r.id=target AND r.store_id=target_store AND b.published) THEN RETURN NULL; END IF;
 WITH lines AS MATERIALIZED (
  SELECT c.quantity,i.id,i.store_id,i.unit,i.price_minor,i.currency,p.title,i.stock_id,
   greatest(0,inventory.saleable_lot_qty(s.id,s.available_qty)) AS saleable
  FROM catalog.bundle_recipe_components c
  JOIN catalog.store_items i ON i.id=c.item_id AND i.store_id=c.store_id AND i.available
  JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
  JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
  JOIN catalog.effective_products p ON p.id=v.product_id AND p.store_id=v.store_id
  JOIN inventory.stock s ON s.id=i.stock_id
  WHERE c.recipe_id=target AND c.store_id=target_store
 ), demands AS (
  SELECT stock_id,sum(quantity::bigint) demand,min(saleable) saleable FROM lines GROUP BY stock_id
 )
 SELECT (SELECT min(floor(saleable::numeric/demand))::bigint FROM demands),count(*)::integer,count(DISTINCT currency)::integer,
  sum(price_minor::numeric*quantity),jsonb_agg(jsonb_build_object('quantity',quantity,'offer',
   jsonb_build_object('id',id,'storeId',store_id,'title',title,'unit',unit,'priceMinor',price_minor,
    'currency',currency,'stockQty',saleable)) ORDER BY id)
 INTO capacity,n,currencies,total,result FROM lines;
 IF capacity IS NULL OR capacity<1 OR n<>(SELECT count(*) FROM catalog.bundle_recipe_components WHERE recipe_id=target)
 OR currencies<>1 OR total>9007199254740991 THEN RETURN NULL; END IF;
 RETURN jsonb_build_object('id',target,'name',(SELECT name FROM catalog.bundle_recipes WHERE id=target),
  'components',result,'maxBundles',capacity);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.public_bundle_recipes(target_store bigint, after_id uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(page.value ORDER BY page.id),'[]'::jsonb) FROM (
  SELECT r.id,catalog.public_bundle_recipe(r.id,target_store) AS value
  FROM catalog.bundle_recipes r JOIN catalog.bundle_publications b ON b.recipe_id=r.id AND b.published
  WHERE r.store_id=target_store AND (after_id IS NULL OR r.id>after_id)
   AND catalog.public_bundle_recipe(r.id,target_store) IS NOT NULL
  ORDER BY r.id LIMIT 24
 ) page;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.public_catalogue_lookup(target bigint, wanted bigint[]) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF wanted IS NULL OR cardinality(wanted) NOT BETWEEN 1 AND 50 OR
    EXISTS(SELECT FROM unnest(wanted) id WHERE id IS NULL OR id<1 OR id>9007199254740991) OR
    (SELECT count(DISTINCT id) FROM unnest(wanted) id)<>cardinality(wanted)
 THEN RAISE EXCEPTION 'invalid offer identities' USING ERRCODE='22023'; END IF;
 RETURN catalog.public_catalogue_selection(target,0,wanted);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.public_catalogue_page(target bigint, after_id bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT catalog.public_catalogue_selection(target,after_id,NULL);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.public_catalogue_selection(target bigint, after_id bigint, wanted bigint[]) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce(jsonb_agg(page.item ORDER BY page.id),'[]'::jsonb)
    FROM (
      SELECT i.id,jsonb_build_object('id',i.id,'storeId',i.store_id,'title',p.title,
        'unit',i.unit,'priceMinor',i.price_minor,'currency',i.currency,
        'stockQty',greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty),'centralStockQty',inventory.saleable_lot_qty(s.id,s.available_qty),
        'pickupStock',coalesce(b.balances,'[]'::jsonb)) || jsonb_strip_nulls(jsonb_build_object('category',catalog.public_offer_category(p.shared_variant_id),
            'comparisonPrice',catalog.fixed_pack_comparison(i.stock_id,i.price_minor))) AS item
      FROM merchants.direct_stores store
      JOIN catalog.store_items i ON i.store_id=store.id AND i.available AND NOT EXISTS (SELECT FROM inventory.variable_sale_units measured WHERE measured.stock_id=i.stock_id)
      JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
      JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
      JOIN catalog.effective_products p ON p.id=v.product_id AND p.store_id=v.store_id
      JOIN inventory.stock s ON s.id=i.stock_id
      CROSS JOIN LATERAL (
        SELECT max(inventory.saleable_lot_qty(located.id,located.available_qty)) AS max_qty,
          jsonb_agg(jsonb_build_object('branchId',located.branch_id,'stockQty',inventory.saleable_lot_qty(located.id,located.available_qty))
                    ORDER BY located.branch_id) AS balances
        FROM inventory.stock located
        JOIN merchants.available_pickup_branches pub ON pub.store_id=located.branch_store_id AND pub.id=located.branch_id
        WHERE store.pickup_enabled AND located.parent_stock_id=s.id AND inventory.saleable_lot_qty(located.id,located.available_qty)>0
      ) b
      WHERE store.id=target AND i.id>after_id AND (wanted IS NULL OR i.id=ANY(wanted)) AND greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty)>0
      ORDER BY i.id LIMIT CASE WHEN wanted IS NULL THEN 24 ELSE 50 END
    ) page;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.public_catalogue_with_pickup(target bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce(jsonb_agg(jsonb_build_object('id',i.id,'storeId',i.store_id,'title',p.title,
        'unit',i.unit,'priceMinor',i.price_minor,'currency',i.currency,
        'stockQty',greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty),'centralStockQty',inventory.saleable_lot_qty(s.id,s.available_qty),
        'pickupStock',coalesce(b.balances,'[]'::jsonb)) || jsonb_strip_nulls(jsonb_build_object('category',catalog.public_offer_category(p.shared_variant_id),
            'comparisonPrice',catalog.fixed_pack_comparison(i.stock_id,i.price_minor))) ORDER BY i.id),'[]'::jsonb)
    FROM merchants.direct_stores store
    JOIN catalog.store_items i ON i.store_id=store.id AND i.available AND NOT EXISTS (SELECT FROM inventory.variable_sale_units measured WHERE measured.stock_id=i.stock_id)
    JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
    JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
    JOIN catalog.effective_products p ON p.id=v.product_id AND p.store_id=v.store_id
    JOIN inventory.stock s ON s.id=i.stock_id
    CROSS JOIN LATERAL (
      SELECT max(inventory.saleable_lot_qty(located.id,located.available_qty)) AS max_qty,
        jsonb_agg(jsonb_build_object('branchId',located.branch_id,'stockQty',inventory.saleable_lot_qty(located.id,located.available_qty))
                  ORDER BY located.branch_id) AS balances
      FROM inventory.stock located
      JOIN merchants.available_pickup_branches pub ON pub.store_id=located.branch_store_id AND pub.id=located.branch_id
      WHERE store.pickup_enabled AND located.parent_stock_id=s.id AND inventory.saleable_lot_qty(located.id,located.available_qty)>0
    ) b
    WHERE store.id=target AND greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty)>0;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.public_central_catalogue(target bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',i.id,'storeId',i.store_id,
  'title',i.title,'unit',i.unit,'priceMinor',i.price_minor,'currency',i.currency,'stockQty',i.stock_qty)
  || jsonb_strip_nulls(jsonb_build_object('category',catalog.public_offer_category(p.shared_variant_id),
            'comparisonPrice',catalog.fixed_pack_comparison(item.stock_id,i.price_minor)))
  ORDER BY i.id),'[]'::jsonb)
 FROM catalog.public_store_items i
 JOIN catalog.store_items item ON item.id=i.id AND item.store_id=i.store_id
 JOIN catalog.store_skus k ON k.id=item.sku_id AND k.store_id=item.store_id
 JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
 JOIN catalog.effective_products p ON p.id=v.product_id AND p.store_id=v.store_id
 WHERE i.store_id=target;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.public_gtin_catalogue(target bigint, code text, include_pickup boolean) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce(jsonb_agg(
        jsonb_build_object('id',i.id,'storeId',i.store_id,'title',p.title,'unit',i.unit,
            'priceMinor',i.price_minor,'currency',i.currency,
            'stockQty',CASE WHEN include_pickup THEN greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty) ELSE inventory.saleable_lot_qty(s.id,s.available_qty) END) || jsonb_strip_nulls(jsonb_build_object('category',catalog.public_offer_category(p.shared_variant_id),
            'comparisonPrice',catalog.fixed_pack_comparison(i.stock_id,i.price_minor)))
        || CASE WHEN include_pickup THEN jsonb_build_object('centralStockQty',inventory.saleable_lot_qty(s.id,s.available_qty),
            'pickupStock',coalesce(b.balances,'[]'::jsonb)) ELSE '{}'::jsonb END
        ORDER BY i.id), '[]'::jsonb)
    FROM catalog.effective_sku_gtins g
    JOIN catalog.store_skus k ON k.id=g.sku_id AND k.store_id=g.store_id
    JOIN catalog.store_items i ON i.sku_id=k.id AND i.store_id=k.store_id AND i.available AND NOT EXISTS (SELECT FROM inventory.variable_sale_units measured WHERE measured.stock_id=i.stock_id)
    JOIN merchants.direct_stores store ON store.id=i.store_id
    JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
    JOIN catalog.effective_products p ON p.id=v.product_id AND p.store_id=v.store_id
    JOIN inventory.stock s ON s.id=i.stock_id
    CROSS JOIN LATERAL (
        SELECT max(inventory.saleable_lot_qty(located.id,located.available_qty)) AS max_qty,
            jsonb_agg(jsonb_build_object('branchId',located.branch_id,'stockQty',inventory.saleable_lot_qty(located.id,located.available_qty))
                      ORDER BY located.branch_id) AS balances
        FROM inventory.stock located
        JOIN merchants.available_pickup_branches pub ON pub.store_id=located.branch_store_id AND pub.id=located.branch_id
        WHERE include_pickup AND store.pickup_enabled AND located.parent_stock_id=s.id AND inventory.saleable_lot_qty(located.id,located.available_qty)>0
    ) b
    WHERE g.store_id=target AND g.gtin=code AND catalog.valid_gtin(code)
      AND (CASE WHEN include_pickup THEN greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty) ELSE inventory.saleable_lot_qty(s.id,s.available_qty) END)>0;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.public_image_visible(target_store bigint, target_item bigint) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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

-- +goose StatementBegin
CREATE FUNCTION catalog.public_item_image(target_store bigint, target_item bigint, version text) RETURNS bytea
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT im.content FROM catalog.effective_item_images(target_store) im WHERE im.item_id=target_item AND im.digest=version;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.public_item_images(target_store bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(jsonb_build_object('itemId',im.item_id,'digest',im.digest) ORDER BY im.item_id),'[]'::jsonb)
 FROM catalog.effective_item_images(target_store) im;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.public_item_images_for(target_store bigint, items bigint[]) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(jsonb_build_object('itemId',im.item_id,'digest',im.digest) ORDER BY im.item_id),'[]'::jsonb)
 FROM catalog.effective_item_images(target_store) im WHERE cardinality(items) BETWEEN 1 AND 24 AND im.item_id=ANY(items);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.public_offer_category(shared_variant bigint) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('id',c.id,'nameAr',c.name_ar,'nameEn',c.name_en,'aliases',c.aliases,
  'parentId',c.parent_id,'sortOrder',c.sort_order,'icon',c.icon)
 FROM catalog.shared_variants v JOIN catalog.shared_products p ON p.id=v.product_id
 JOIN catalog.product_categories c ON c.id=p.category_id AND c.active WHERE v.id=shared_variant;
$$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION catalog.public_offer_search_query(query text, OUT needle text, OUT terms text[]) RETURNS record
    LANGUAGE sql IMMUTABLE STRICT
    SET search_path TO 'pg_catalog'
    AS $_$
 SELECT n.needle,regexp_split_to_array(n.needle COLLATE pg_catalog.pg_unicode_fast,'[[:space:]]+')
 FROM (SELECT regexp_replace(catalog.offer_search_text(query) COLLATE pg_catalog.pg_unicode_fast,
                             '^[[:space:]]+|[[:space:]]+$','','g') AS needle) n;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.public_product_categories(after_id bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(catalog.category_json(c)-'revision'-'active' ORDER BY c.id),'[]'::jsonb)
 FROM (SELECT * FROM catalog.product_categories WHERE active AND id>after_id ORDER BY id LIMIT 100) c
 WHERE after_id BETWEEN 0 AND 9007199254740991;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.public_related_catalogue(target bigint, anchor_id bigint, after_id bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 WITH anchor AS MATERIALIZED (
   SELECT i.id, sv.product_id
   FROM merchants.direct_stores store
   JOIN catalog.store_items i ON i.store_id=store.id AND i.id=anchor_id AND i.available
   JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
   JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
   JOIN catalog.products p ON p.id=v.product_id AND p.store_id=v.store_id
   LEFT JOIN catalog.shared_variants sv ON sv.id=p.shared_variant_id
   WHERE store.id=target AND jsonb_array_length(catalog.public_catalogue_selection(target,0,ARRAY[i.id]))=1
 ), candidates AS (
   SELECT i.id
   FROM anchor a
   JOIN catalog.store_items i ON i.store_id=target AND i.available AND i.id>after_id
   JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
   JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
   JOIN catalog.products p ON p.id=v.product_id AND p.store_id=v.store_id
   LEFT JOIN catalog.shared_variants sv ON sv.id=p.shared_variant_id
   WHERE i.id<>a.id AND a.product_id IS NOT NULL AND sv.product_id=a.product_id
     AND jsonb_array_length(catalog.public_catalogue_selection(target,0,ARRAY[i.id]))=1
   ORDER BY i.id LIMIT CASE WHEN after_id=0 THEN 23 ELSE 24 END
 ), selected AS MATERIALIZED (
 SELECT CASE WHEN EXISTS(SELECT FROM anchor)
   THEN catalog.public_catalogue_selection(target,after_id,
     coalesce((SELECT array_agg(id ORDER BY id) FROM candidates),ARRAY[]::bigint[]) ||
     CASE WHEN after_id=0 THEN ARRAY[(SELECT id FROM anchor)] ELSE ARRAY[]::bigint[] END)
   ELSE NULL END AS payload
 )
 SELECT CASE WHEN payload IS NULL THEN NULL ELSE coalesce((
  SELECT jsonb_agg(entry.offer || jsonb_strip_nulls(jsonb_build_object('productTitle',sp.title,'optionLabel',sv.label))
                   ORDER BY (entry.offer->>'id')::bigint)
  FROM jsonb_array_elements(payload) entry(offer)
  JOIN catalog.store_items i ON i.id=(entry.offer->>'id')::bigint AND i.store_id=target
  JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
  JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
  JOIN catalog.products p ON p.id=v.product_id AND p.store_id=v.store_id
  LEFT JOIN catalog.shared_variants sv ON sv.id=p.shared_variant_id
  LEFT JOIN catalog.shared_products sp ON sp.id=sv.product_id
 ),'[]'::jsonb) END FROM selected;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.public_variable_offer(target_store bigint, target_item bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('storeId',i.store_id,'itemId',i.id,'title',p.title,'kind',v.kind,
  'baseUnit',inventory.measured_base_unit(v.kind),'basisBase',v.basis_base,
  'rateMinor',i.price_minor,'currency',i.currency,'revision',terms.revision::text,
  'availableBase',greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty),
  'centralAvailableBase',inventory.saleable_lot_qty(s.id,s.available_qty),
  'pickupStock',coalesce(b.balances,'[]'::jsonb))
 FROM merchants.direct_stores store
 JOIN catalog.store_items i ON i.store_id=store.id AND i.available
 JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
 JOIN catalog.variants variant ON variant.id=k.variant_id AND variant.store_id=k.store_id
 JOIN catalog.effective_products p ON p.id=variant.product_id AND p.store_id=variant.store_id
 JOIN inventory.stock s ON s.id=i.stock_id
 JOIN inventory.variable_sale_units v ON v.stock_id=s.id
 JOIN catalog.variable_offer_terms terms ON terms.item_id=i.id
 CROSS JOIN LATERAL (
  SELECT max(inventory.saleable_lot_qty(located.id,located.available_qty)) AS max_qty,
   jsonb_agg(jsonb_build_object('branchId',located.branch_id,
     'availableBase',inventory.saleable_lot_qty(located.id,located.available_qty)) ORDER BY located.branch_id) AS balances
  FROM inventory.stock located JOIN merchants.available_pickup_branches pub
   ON pub.store_id=located.branch_store_id AND pub.id=located.branch_id
  WHERE store.pickup_enabled AND located.parent_stock_id=s.id
   AND inventory.saleable_lot_qty(located.id,located.available_qty)>0
 ) b
 WHERE store.id=target_store AND i.id=target_item
  AND greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty)>0;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.public_variable_offers(target_store bigint, after_id bigint, code text) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(page.offer ORDER BY page.id),'[]'::jsonb)
 FROM (SELECT i.id,catalog.public_variable_offer(target_store,i.id) AS offer
  FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
  WHERE i.store_id=target_store AND i.id>after_id AND
    (code IS NULL OR (catalog.valid_gtin(code) AND EXISTS(SELECT FROM catalog.effective_sku_gtins g
      WHERE g.store_id=i.store_id AND g.sku_id=i.sku_id AND g.gtin=code)))
    AND catalog.public_variable_offer(target_store,i.id) IS NOT NULL
  ORDER BY i.id LIMIT 24) page;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.rename_private_product(target_sku uuid, target_store bigint, product_title text) RETURNS void
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE linked bigint; actual text;
BEGIN
 SELECT p.shared_variant_id,e.title INTO linked,actual FROM catalog.store_skus k
 JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
 JOIN catalog.products p ON p.id=v.product_id AND p.store_id=v.store_id
 JOIN catalog.effective_products e ON e.id=p.id
 WHERE k.id=target_sku AND k.store_id=target_store;
 IF NOT FOUND THEN RAISE EXCEPTION 'Missing product'; END IF;
 IF linked IS NOT NULL THEN
  IF actual<>product_title THEN RAISE EXCEPTION 'Shared identity is managed by catalogue' USING ERRCODE='40001'; END IF;
  RETURN;
 END IF;
 UPDATE catalog.products SET title=product_title WHERE id=(SELECT v.product_id FROM catalog.store_skus k
 JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id WHERE k.id=target_sku AND k.store_id=target_store)
 AND store_id=target_store;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.request_promotion(subject uuid, target_store bigint, request_key uuid, source_variant bigint, consent boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE p catalog.shared_products%ROWTYPE; v catalog.shared_variants%ROWTYPE; prior catalog.catalogue_proposals%ROWTYPE;
 result bigint; snapshot jsonb;
BEGIN
 IF NOT catalog.shared_store_access(subject,target_store) THEN RETURN NULL; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR consent IS DISTINCT FROM true
 OR source_variant IS NULL OR source_variant<1 THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.proposals:'||target_store::text,0));
 SELECT * INTO prior FROM catalog.catalogue_proposals WHERE store_id=target_store AND request_id=request_key;
 IF FOUND THEN
  IF prior.promotion_product_id IS NOT NULL AND EXISTS(SELECT FROM jsonb_array_elements(prior.promotion_snapshot->'variants') x
   WHERE (x->>'variantId')::bigint=source_variant)
  THEN RETURN catalog.proposal_json(prior.id); END IF;
  RETURN '409'::jsonb;
 END IF;
 SELECT sp.* INTO p FROM catalog.shared_products sp JOIN catalog.shared_variants sv ON sv.product_id=sp.id
 WHERE sv.id=source_variant AND sp.scope_store_id=target_store FOR UPDATE OF sp;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM catalog.shared_variants WHERE product_id=p.id ORDER BY id FOR SHARE;
 SELECT * INTO v FROM catalog.shared_variants WHERE id=source_variant;
 snapshot:=catalog.promotion_snapshot(p.id);
 IF EXISTS(SELECT FROM catalog.catalogue_proposals WHERE promotion_product_id=p.id AND state='pending')
 THEN RETURN '409'::jsonb; END IF;
 INSERT INTO catalog.catalogue_proposals(store_id,request_id,submitted_by,scope,title,brand,label,attributes,gtin,
  promotion_product_id,promotion_snapshot,consent_at)
 VALUES(target_store,request_key,subject,'shared',p.title,p.brand,v.label,v.attributes,coalesce(v.gtin,''),p.id,snapshot,clock_timestamp())
 RETURNING id INTO result;
 RETURN catalog.proposal_json(result);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.resolve_category_request(subject uuid, target bigint, expected bigint, decision text, linked bigint, note_value text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE r catalog.product_category_requests%ROWTYPE; chosen bigint; result jsonb;
BEGIN
 IF NOT catalog.lock_category_operator(subject) THEN RETURN NULL; END IF;
 IF decision IS NULL OR decision NOT IN ('approve','reject') OR note_value IS NULL OR char_length(note_value)>500
  OR note_value ~ '[[:cntrl:]]' OR (decision='reject' AND (linked IS NOT NULL OR btrim(note_value)=''))
  THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO r FROM catalog.product_category_requests WHERE id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF r.state<>'pending' THEN RETURN '409'::jsonb; END IF;
 IF expected IS NULL OR expected<>r.revision THEN RETURN '409'::jsonb; END IF;
 IF decision='approve' THEN
  IF linked IS NOT NULL THEN
   SELECT id INTO chosen FROM catalog.product_categories WHERE id=linked AND active FOR SHARE;
   IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  ELSE
   result:=catalog.manage_product_category(subject,'create',0,r.request_id,NULL,
    jsonb_build_object('nameAr',r.name_ar,'nameEn','','aliases','[]'::jsonb,'active',true,
     'parentId',r.parent_id,'sortOrder',0,'icon','grid'));
   IF jsonb_typeof(result)<>'object' THEN RETURN result; END IF;
   chosen:=(result->>'id')::bigint;
  END IF;
 END IF;
 UPDATE catalog.product_category_requests SET state=CASE decision WHEN 'approve' THEN 'approved' ELSE 'rejected' END,
  category_id=chosen,note=note_value,reviewed_by=subject,revision=revision+1 WHERE id=target RETURNING * INTO r;
 RETURN catalog.category_request_json(r);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.resolve_proposal(subject uuid, target bigint, action_value text, chosen bigint, note_value text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE p catalog.catalogue_proposals%ROWTYPE; product bigint; variant bigint; scope_id bigint; existing_scope bigint; existing_code text; existing_category bigint;
BEGIN
 IF NOT catalog.shared_operator(subject) THEN RETURN NULL; END IF;
 IF action_value IS NULL OR action_value NOT IN ('create','link','reject') OR chosen IS NULL OR chosen<0
 OR (action_value='link' AND chosen=0) OR (action_value<>'link' AND chosen<>0)
 OR note_value IS NULL OR char_length(note_value)>500 OR note_value ~ '[[:cntrl:]]'
 OR (action_value='reject' AND btrim(note_value)='') THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO p FROM catalog.catalogue_proposals WHERE id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF p.state<>'pending' THEN
  IF p.decision=action_value AND p.note=note_value AND (action_value<>'link' OR p.variant_id=chosen) THEN
   RETURN catalog.proposal_json(target);
  END IF;
  RETURN '409'::jsonb;
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.proposals:'||p.store_id::text,0));
 IF p.promotion_product_id IS NOT NULL AND action_value<>'reject' THEN
  IF action_value<>'create' THEN RETURN '409'::jsonb; END IF;
  -- A publication must retain an active platform classification.
  PERFORM 1 FROM catalog.product_categories c JOIN catalog.shared_products sp ON sp.category_id=c.id
   WHERE sp.id=p.promotion_product_id AND c.active FOR SHARE OF c;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  PERFORM 1 FROM catalog.shared_products WHERE id=p.promotion_product_id AND scope_store_id=p.store_id FOR UPDATE;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  PERFORM 1 FROM catalog.shared_variants WHERE product_id=p.promotion_product_id ORDER BY id FOR UPDATE;
  IF catalog.promotion_snapshot(p.promotion_product_id) IS DISTINCT FROM p.promotion_snapshot THEN RETURN '409'::jsonb; END IF;
  -- Changing the scope publishes every reviewed variant and image together.
  UPDATE catalog.shared_products SET scope_store_id=NULL,revision=revision+1 WHERE id=p.promotion_product_id;
  UPDATE catalog.shared_variants SET scope_store_id=NULL WHERE product_id=p.promotion_product_id;
  UPDATE catalog.store_items i SET revision=i.revision+1 FROM catalog.store_skus k
   JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
   JOIN catalog.products sp ON sp.id=v.product_id AND sp.store_id=v.store_id
   JOIN catalog.shared_variants sv ON sv.id=sp.shared_variant_id
   WHERE i.sku_id=k.id AND sv.product_id=p.promotion_product_id;
  SELECT id INTO variant FROM catalog.shared_variants WHERE product_id=p.promotion_product_id
   AND label=p.label;
  IF NOT FOUND THEN RAISE EXCEPTION 'Missing promoted variant'; END IF;
  INSERT INTO catalog.shared_catalogue_events(product_id,actor,action,details)
  VALUES(p.promotion_product_id,subject,'publish_store_product',jsonb_build_object('proposalId',p.id,'storeId',p.store_id));
  UPDATE catalog.catalogue_proposals SET state='approved',variant_id=variant,decision='create',note=note_value,
   reviewed_by=subject,reviewed_at=clock_timestamp() WHERE id=target;
  RETURN catalog.proposal_json(target);
 END IF;
 IF action_value<>'reject' AND p.promotion_product_id IS NULL AND p.category_id IS NULL THEN RETURN '409'::jsonb; END IF;
 IF action_value<>'reject' AND p.category_id IS NOT NULL THEN
  PERFORM 1 FROM catalog.product_categories WHERE id=p.category_id AND active FOR SHARE;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
 END IF;
 scope_id:=CASE WHEN p.scope='store' THEN p.store_id ELSE NULL END;
 IF action_value='link' THEN
  SELECT v.id,v.scope_store_id,v.gtin,sp.category_id INTO variant,existing_scope,existing_code,existing_category
  FROM catalog.shared_variants v JOIN catalog.shared_products sp ON sp.id=v.product_id WHERE v.id=chosen FOR SHARE OF v,sp;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  IF (p.category_id IS NOT NULL AND existing_category IS DISTINCT FROM p.category_id) OR existing_scope IS DISTINCT FROM scope_id OR (p.gtin<>'' AND p.gtin IS DISTINCT FROM existing_code)
  THEN RETURN '409'::jsonb; END IF;
 ELSIF action_value='create' THEN
  -- Reuse a matching identity only through an explicit operator link.
  IF EXISTS(SELECT FROM catalog.shared_variants v JOIN catalog.shared_products sp ON sp.id=v.product_id
   WHERE (sp.scope_store_id IS NULL OR sp.scope_store_id=p.store_id) AND
   ((p.gtin<>'' AND v.gtin=p.gtin) OR (lower(sp.title)=lower(p.title) AND lower(sp.brand)=lower(p.brand)
   AND lower(v.label)=lower(p.label)))) THEN RETURN '409'::jsonb; END IF;
  SELECT id,category_id INTO product,existing_category FROM catalog.shared_products WHERE scope_store_id IS NOT DISTINCT FROM scope_id
   AND lower(title)=lower(p.title) AND lower(brand)=lower(p.brand) FOR UPDATE;
  IF NOT FOUND THEN
   INSERT INTO catalog.shared_products(title,brand,scope_store_id,category_id) VALUES(p.title,p.brand,scope_id,p.category_id) RETURNING id INTO product;
  ELSE
   IF existing_category IS DISTINCT FROM p.category_id THEN RETURN '409'::jsonb; END IF;
   UPDATE catalog.shared_products SET revision=revision+1 WHERE id=product;
  END IF;
  INSERT INTO catalog.shared_variants(product_id,label,attributes,gtin)
   VALUES(product,p.label,p.attributes,nullif(p.gtin,'')) RETURNING id INTO variant;
 END IF;
 UPDATE catalog.catalogue_proposals SET state=CASE WHEN action_value='reject' THEN 'rejected' ELSE 'approved' END,
  variant_id=variant,decision=action_value,note=note_value,reviewed_by=subject,reviewed_at=clock_timestamp() WHERE id=target;
 RETURN catalog.proposal_json(target);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.review_shared_catalogue(subject uuid, term_title text, term_brand text, term_label text, term_code text, excluded bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
 IF NOT catalog.shared_operator(subject) THEN RETURN NULL; END IF;
 IF term_title IS NULL OR char_length(term_title) NOT BETWEEN 1 AND 120 OR term_title<>btrim(term_title)
 OR term_brand IS NULL OR char_length(term_brand)>120 OR term_brand<>btrim(term_brand)
 OR term_label IS NULL OR char_length(term_label)>120 OR term_label<>btrim(term_label)
 OR (term_title||term_brand||term_label) ~ '[[:cntrl:]]'
 OR term_code IS NULL OR (term_code<>'' AND NOT catalog.valid_gtin(term_code))
 OR excluded IS NULL OR excluded NOT BETWEEN 0 AND 9007199254740991 THEN RETURN '400'::jsonb; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('reason',x.reason,'variant',catalog.shared_variant_json(x.id))
  ORDER BY x.priority,x.id),'[]'::jsonb) INTO result
 FROM (
  SELECT v.id,
   CASE WHEN term_code<>'' AND v.gtin=term_code THEN 'gtin'
    WHEN term_label<>'' AND lower(v.label)=lower(term_label) THEN 'variant' ELSE 'product' END AS reason,
   CASE WHEN term_code<>'' AND v.gtin=term_code THEN 0
    WHEN term_label<>'' AND lower(v.label)=lower(term_label) THEN 1 ELSE 2 END AS priority
  FROM catalog.shared_variants v JOIN catalog.shared_products p ON p.id=v.product_id
  WHERE p.scope_store_id IS NULL AND v.id<>excluded AND ((term_code<>'' AND v.gtin=term_code)
   OR (lower(p.title)=lower(term_title) AND lower(p.brand)=lower(term_brand)))
  ORDER BY priority,v.id LIMIT 50
 ) x;
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.save_bundle_recipe(subject uuid, target_store bigint, request_key uuid, recipe_name text, items bigint[], units integer[]) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF EXISTS(SELECT FROM unnest(items) x WHERE inventory.is_variable_offer(target_store,x)) THEN RETURN '404'::jsonb; END IF;
 RETURN catalog.save_bundle_recipe_legacy(subject,target_store,request_key,recipe_name,items,units);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.save_bundle_recipe_legacy(subject uuid, target_store bigint, request_key uuid, recipe_name text, items bigint[], units integer[]) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE prior catalog.bundle_recipes%ROWTYPE; result uuid; matched integer;
BEGIN
 IF NOT catalog.bundle_owner(subject,target_store) THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
 OR recipe_name IS NULL OR char_length(recipe_name) NOT BETWEEN 1 AND 120 OR recipe_name<>btrim(recipe_name)
 OR recipe_name ~ '[[:cntrl:]]' OR items IS NULL OR units IS NULL OR cardinality(items) NOT BETWEEN 1 AND 50
 OR cardinality(items)<>cardinality(units) OR (SELECT count(DISTINCT id) FROM unnest(items) id)<>cardinality(items)
 OR EXISTS(SELECT FROM unnest(items,units) r(id,qty)
  WHERE id IS NULL OR id NOT BETWEEN 1 AND 9007199254740991 OR qty IS NULL OR qty NOT BETWEEN 1 AND 10000)
 THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.bundle:'||target_store::text||':'||request_key::text,0));
 SELECT * INTO prior FROM catalog.bundle_recipes WHERE store_id=target_store AND request_id=request_key;
 IF FOUND THEN
  IF prior.name<>recipe_name OR EXISTS(
   SELECT FROM (SELECT item_id,quantity FROM catalog.bundle_recipe_components WHERE recipe_id=prior.id) a
   FULL JOIN unnest(items,units) b(id,qty) ON a.item_id=b.id AND a.quantity=b.qty
   WHERE a.item_id IS NULL OR b.id IS NULL)
  THEN RETURN '409'::jsonb; END IF;
  RETURN catalog.bundle_recipe_json(prior.id);
 END IF;
 PERFORM i.id FROM catalog.store_items i WHERE i.store_id=target_store AND i.id=ANY(items)
 ORDER BY i.id FOR SHARE;
 SELECT count(*)::integer INTO matched FROM catalog.store_items
 WHERE store_id=target_store AND id=ANY(items) AND available;
 IF matched<>cardinality(items) THEN RETURN '409'::jsonb; END IF;
 INSERT INTO catalog.bundle_recipes(store_id,request_id,name) VALUES(target_store,request_key,recipe_name) RETURNING id INTO result;
 INSERT INTO catalog.bundle_recipe_components(recipe_id,store_id,item_id,quantity)
 SELECT result,target_store,id,qty FROM unnest(items,units) r(id,qty);
 RETURN catalog.bundle_recipe_json(result);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.save_shared_product(subject uuid, target_product bigint, expected bigint, product_title text, product_brand text, variant_label text, attrs jsonb, code text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE product bigint; variant bigint; rev bigint;
BEGIN
 IF NOT catalog.shared_operator(subject) THEN RETURN NULL; END IF;
 IF product_title IS NULL OR char_length(product_title) NOT BETWEEN 1 AND 120 OR product_title<>btrim(product_title)
 OR product_brand IS NULL OR char_length(product_brand)>120 OR product_brand<>btrim(product_brand)
 OR product_title ~ '[[:cntrl:]]' OR product_brand ~ '[[:cntrl:]]'
 OR variant_label IS NULL OR char_length(variant_label) NOT BETWEEN 1 AND 120 OR variant_label<>btrim(variant_label)
 OR char_length(product_title)+char_length(variant_label)+3>120
 OR variant_label ~ '[[:cntrl:]]' OR attrs IS NULL OR jsonb_typeof(attrs)<>'object' OR octet_length(attrs::text)>2048
 OR EXISTS(SELECT FROM jsonb_each(attrs) a WHERE jsonb_typeof(a.value) NOT IN ('string','number','boolean'))
 OR code IS NULL OR (code<>'' AND NOT catalog.valid_gtin(code)) THEN RETURN '400'::jsonb; END IF;
 IF target_product=0 THEN
  INSERT INTO catalog.shared_products(title,brand) VALUES(product_title,product_brand) RETURNING id INTO product;
 ELSE
  SELECT id,revision INTO product,rev FROM catalog.shared_products WHERE id=target_product FOR UPDATE;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  IF expected IS NULL OR expected<>rev THEN RETURN '409'::jsonb; END IF;
  IF NOT EXISTS(SELECT FROM catalog.shared_products WHERE id=product AND title=product_title AND brand=product_brand)
  THEN RETURN '409'::jsonb; END IF;
 END IF;
 INSERT INTO catalog.shared_variants(product_id,label,attributes,gtin)
 VALUES(product,variant_label,attrs,nullif(code,'')) RETURNING id INTO variant;
 IF target_product<>0 THEN UPDATE catalog.shared_products SET revision=revision+1 WHERE id=product; END IF;
 INSERT INTO catalog.shared_catalogue_events(product_id,actor,action,details)
 VALUES(product,subject,'create_variant',catalog.shared_variant_json(variant));
 RETURN catalog.shared_variant_json(variant);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.search_public_store_catalogue(target bigint, include_pickup boolean, query text) RETURNS jsonb
    LANGUAGE sql STABLE STRICT SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(jsonb_agg(entry.offer ORDER BY score.rank DESC,(entry.offer->>'id')::bigint),'[]'::jsonb)
 FROM catalog.public_offer_search_query(query) q
 CROSS JOIN LATERAL jsonb_array_elements(CASE WHEN include_pickup
   THEN catalog.public_catalogue_with_pickup(target) ELSE catalog.public_central_catalogue(target) END) entry(offer)
 CROSS JOIN LATERAL catalog.offer_search_score((entry.offer->>'id')::bigint,entry.offer->>'title',entry.offer->>'unit',
                     entry.offer->'category',q.needle,q.terms) score(rank)
 WHERE score.rank IS NOT NULL;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.set_bundle_publication(subject uuid, target_store bigint, recipe uuid, request_key uuid, expected integer, desired boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE prior catalog.bundle_publication_commands%ROWTYPE; current_revision integer; current_state boolean;
BEGIN
 IF NOT catalog.bundle_owner(subject,target_store) THEN RETURN '404'::jsonb; END IF;
 IF recipe IS NULL OR request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
 OR expected IS NULL OR expected NOT BETWEEN 0 AND 2147483646 OR desired IS NULL THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.bundle-publication:'||target_store::text||':'||request_key::text,0));
 SELECT * INTO prior FROM catalog.bundle_publication_commands WHERE store_id=target_store AND request_id=request_key;
 IF FOUND THEN
  IF (prior.recipe_id,prior.expected_revision,prior.published) IS DISTINCT FROM (recipe,expected,desired) THEN RETURN '409'::jsonb; END IF;
  RETURN jsonb_build_object('recipeId',recipe,'requestId',request_key,'published',desired,'revision',prior.resulting_revision);
 END IF;
 PERFORM id FROM catalog.bundle_recipes WHERE id=recipe AND store_id=target_store FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT published,revision INTO current_state,current_revision FROM catalog.bundle_publications WHERE recipe_id=recipe;
 current_state:=coalesce(current_state,false); current_revision:=coalesce(current_revision,0);
 IF current_revision<>expected OR current_state=desired THEN RETURN '409'::jsonb; END IF;
 IF desired AND EXISTS(
  SELECT FROM catalog.bundle_recipe_components c JOIN catalog.store_items i ON i.id=c.item_id AND i.store_id=c.store_id
  WHERE c.recipe_id=recipe AND NOT i.available
 ) THEN RETURN '409'::jsonb; END IF;
 IF desired AND (SELECT count(DISTINCT i.currency) FROM catalog.bundle_recipe_components c
  JOIN catalog.store_items i ON i.id=c.item_id WHERE c.recipe_id=recipe)<>1 THEN RETURN '409'::jsonb; END IF;
 INSERT INTO catalog.bundle_publications(recipe_id,store_id,published,revision) VALUES(recipe,target_store,desired,expected+1)
 ON CONFLICT(recipe_id) DO UPDATE SET published=excluded.published,revision=excluded.revision;
 INSERT INTO catalog.bundle_publication_commands VALUES(target_store,request_key,recipe,expected,desired,expected+1);
 RETURN jsonb_build_object('recipeId',recipe,'requestId',request_key,'published',desired,'revision',expected+1);
END;
$$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION catalog.set_owner_gtin(subject uuid, target_store bigint, target_item bigint, expected text, next_code text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE sku uuid; existing text;
BEGIN
 IF expected IS NULL OR next_code IS NULL OR (expected<>'' AND NOT catalog.valid_gtin(expected))
   OR (next_code<>'' AND NOT catalog.valid_gtin(next_code)) THEN RETURN 400; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.gtin:'||target_store::text,0));
 SELECT i.sku_id INTO sku FROM catalog.owner_items o JOIN catalog.store_items i ON i.id=o.id
 WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id=target_item FOR UPDATE OF i;
 IF NOT FOUND THEN RETURN 404; END IF;
 IF EXISTS(SELECT FROM catalog.store_skus k JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
 JOIN catalog.products p ON p.id=v.product_id AND p.store_id=v.store_id WHERE k.id=sku AND p.shared_variant_id IS NOT NULL)
 THEN
  SELECT gtin INTO existing FROM catalog.effective_sku_gtins WHERE sku_id=sku;
  RETURN CASE WHEN coalesce(existing,'')=next_code THEN 200 ELSE 409 END;
 END IF;
 SELECT gtin INTO existing FROM catalog.sku_gtins WHERE sku_id=sku;
 existing:=coalesce(existing,'');
 IF existing=next_code THEN RETURN 200; END IF;
 IF existing<>expected THEN RETURN 409; END IF;
 IF next_code<>'' AND EXISTS(SELECT FROM catalog.effective_sku_gtins WHERE store_id=target_store AND gtin=next_code AND sku_id<>sku)
   THEN RETURN 409; END IF;
 DELETE FROM catalog.sku_gtins WHERE sku_id=sku;
 IF next_code<>'' THEN INSERT INTO catalog.sku_gtins(sku_id,store_id,gtin) VALUES(sku,target_store,next_code); END IF;
 RETURN 200;
END;
$$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION catalog.set_variant_scope() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 SELECT scope_store_id INTO NEW.scope_store_id FROM catalog.shared_products WHERE id=NEW.product_id;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION catalog.shared_operator(subject uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT EXISTS(SELECT FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
 WHERE l.provider_subject=subject AND o.state='active');
$$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION catalog.shared_variant_json(target bigint) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('productId',p.id,'variantId',v.id,'title',p.title,'brand',p.brand,
  'label',v.label,'attributes',v.attributes,'gtin',coalesce(v.gtin,''),'revision',p.revision::text,
  'scopeStoreId',p.scope_store_id,'categoryId',p.category_id)
 FROM catalog.shared_variants v JOIN catalog.shared_products p ON p.id=v.product_id WHERE v.id=target;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.shared_variant_stores(subject uuid, target bigint, after_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
 IF NOT catalog.shared_operator(subject) THEN RETURN NULL; END IF;
 IF NOT EXISTS(SELECT FROM catalog.shared_variants WHERE id=target) THEN RETURN '404'::jsonb; END IF;
 IF after_id IS NULL OR after_id<0 THEN RETURN '400'::jsonb; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('storeId',s.id,'name',s.name) ORDER BY s.id),'[]'::jsonb)
 INTO result FROM (SELECT st.id,st.name FROM merchants.stores st
 JOIN catalog.products p ON p.store_id=st.id AND p.shared_variant_id=target
 WHERE st.id>after_id ORDER BY st.id LIMIT 50) s;
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.submit_categorized_proposal(subject uuid, target_store bigint, request_key uuid, scope_value text, title_value text, brand_value text, label_value text, attrs jsonb, code text, category bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb; p catalog.catalogue_proposals%ROWTYPE;
BEGIN
 IF NOT catalog.shared_store_access(subject,target_store) THEN RETURN NULL; END IF;
 IF category IS NULL THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.proposals:'||target_store::text,0));
 SELECT * INTO p FROM catalog.catalogue_proposals WHERE store_id=target_store AND request_id=request_key;
 IF FOUND THEN
  IF p.category_id IS DISTINCT FROM category THEN RETURN '409'::jsonb; END IF;
 ELSE
  PERFORM 1 FROM catalog.product_categories WHERE id=category AND active FOR SHARE;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
 END IF;
 result:=catalog.submit_proposal(subject,target_store,request_key,scope_value,title_value,brand_value,label_value,attrs,code);
 IF jsonb_typeof(result)='object' THEN
  UPDATE catalog.catalogue_proposals SET category_id=category WHERE id=(result->>'id')::bigint AND category_id IS NULL;
  RETURN catalog.proposal_json((result->>'id')::bigint);
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.submit_category_request(subject uuid, target_store bigint, request_key uuid, requested_name text, parent bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE r catalog.product_category_requests%ROWTYPE;
BEGIN
 IF NOT catalog.shared_store_access(subject,target_store) THEN RETURN NULL; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR
  requested_name IS NULL OR char_length(requested_name) NOT BETWEEN 1 AND 120 OR requested_name<>btrim(requested_name)
  OR requested_name ~ '[[:cntrl:]]' OR catalog.category_term(requested_name)='' THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.category-request:'||target_store::text,0));
 SELECT * INTO r FROM catalog.product_category_requests WHERE store_id=target_store AND request_id=request_key;
 IF FOUND THEN
  IF (r.submitted_by,r.name_ar,r.parent_id) IS DISTINCT FROM (subject,requested_name,parent) THEN RETURN '409'::jsonb; END IF;
  RETURN catalog.category_request_json(r);
 END IF;
 IF parent IS NOT NULL AND NOT EXISTS(SELECT FROM catalog.product_categories WHERE id=parent AND active) THEN RETURN '409'::jsonb; END IF;
 IF EXISTS(SELECT FROM catalog.product_category_terms WHERE term=catalog.category_term(requested_name)) THEN RETURN '409'::jsonb; END IF;
 INSERT INTO catalog.product_category_requests(request_id,store_id,submitted_by,name_ar,parent_id)
 VALUES(request_key,target_store,subject,requested_name,parent) RETURNING * INTO r;
 RETURN catalog.category_request_json(r);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.submit_proposal(subject uuid, target_store bigint, request_key uuid, scope_value text, title_value text, brand_value text, label_value text, attrs jsonb, code text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE p catalog.catalogue_proposals%ROWTYPE; result bigint;
BEGIN
 IF NOT catalog.shared_store_access(subject,target_store) THEN RETURN NULL; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
 OR scope_value IS NULL OR scope_value NOT IN ('shared','store')
 OR title_value IS NULL OR char_length(title_value) NOT BETWEEN 1 AND 120 OR title_value<>btrim(title_value)
 OR brand_value IS NULL OR char_length(brand_value)>120 OR brand_value<>btrim(brand_value)
 OR label_value IS NULL OR char_length(label_value) NOT BETWEEN 1 AND 120 OR label_value<>btrim(label_value)
 OR char_length(title_value)+char_length(label_value)+3>120
 OR (title_value||brand_value||label_value) ~ '[[:cntrl:]]'
 OR attrs IS NULL OR jsonb_typeof(attrs)<>'object' OR octet_length(attrs::text)>2048
 OR EXISTS(SELECT FROM jsonb_each(attrs) a WHERE jsonb_typeof(a.value) NOT IN ('string','number','boolean'))
 OR code IS NULL OR (code<>'' AND NOT catalog.valid_gtin(code)) THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.proposals:'||target_store::text,0));
 SELECT * INTO p FROM catalog.catalogue_proposals WHERE store_id=target_store AND request_id=request_key;
 IF FOUND THEN
  IF (p.scope,p.title,p.brand,p.label,p.attributes,p.gtin) IS DISTINCT FROM
   (scope_value,title_value,brand_value,label_value,attrs,code) THEN RETURN '409'::jsonb; END IF;
  RETURN catalog.proposal_json(p.id);
 END IF;
 IF EXISTS(SELECT FROM catalog.shared_variants v JOIN catalog.shared_products sp ON sp.id=v.product_id
 WHERE (sp.scope_store_id IS NULL OR sp.scope_store_id=target_store) AND
 ((code<>'' AND v.gtin=code) OR (lower(sp.title)=lower(title_value) AND lower(sp.brand)=lower(brand_value)
 AND lower(v.label)=lower(label_value)))) THEN RETURN '409'::jsonb; END IF;
 INSERT INTO catalog.catalogue_proposals(store_id,request_id,submitted_by,scope,title,brand,label,attributes,gtin)
 VALUES(target_store,request_key,subject,scope_value,title_value,brand_value,label_value,attrs,code) RETURNING id INTO result;
 RETURN catalog.proposal_json(result);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.suggest_product_categories(subject uuid, target_store bigint, titles jsonb) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE title jsonb; normalized text; result jsonb:='[]'; matches jsonb;
BEGIN
 IF NOT catalog.shared_store_access(subject,target_store) THEN RETURN NULL; END IF;
 IF titles IS NULL OR jsonb_typeof(titles)<>'array' THEN RETURN '400'::jsonb; END IF;
 IF jsonb_array_length(titles) NOT BETWEEN 1 AND 100 THEN RETURN '400'::jsonb; END IF;
 FOR title IN SELECT value FROM jsonb_array_elements(titles) LOOP
  IF jsonb_typeof(title)<>'string' OR char_length(title#>>'{}') NOT BETWEEN 1 AND 120
   OR title#>>'{}' ~ '[[:cntrl:]]' THEN RETURN '400'::jsonb; END IF;
  normalized:=catalog.category_term(title#>>'{}');
  SELECT coalesce(jsonb_agg(jsonb_build_object('id',x.id,'nameAr',x.name_ar,'nameEn',x.name_en)
    ORDER BY x.score DESC,x.id),'[]'::jsonb) INTO matches
  FROM (SELECT c.id,c.name_ar,c.name_en,max(char_length(t.term)) score
   FROM catalog.product_category_terms t JOIN catalog.product_categories c ON c.id=t.category_id
   WHERE c.active AND char_length(t.term)>=3 AND strpos(' '||normalized||' ',' '||t.term||' ')>0
   GROUP BY c.id,c.name_ar,c.name_en ORDER BY score DESC,c.id LIMIT 3) x;
  result:=result||jsonb_build_array(matches);
 END LOOP;
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.update_item(subject uuid, target_store bigint, target_item bigint, expected bigint, item_title text, item_unit text, item_price bigint, item_currency text, item_stock integer, item_available boolean) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_item) THEN RETURN 0; END IF;
 RETURN catalog.update_item_legacy(subject,target_store,target_item,expected,item_title,item_unit,item_price,item_currency,item_stock,item_available);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.update_item_legacy(subject uuid, target_store bigint, target_item bigint, expected bigint, item_title text, item_unit text, item_price bigint, item_currency text, item_stock integer, item_available boolean) RETURNS bigint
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

-- +goose StatementBegin
CREATE FUNCTION catalog.update_shared_product(subject uuid, target bigint, expected bigint, new_title text, new_brand text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE p catalog.shared_products%ROWTYPE;
BEGIN
 IF NOT catalog.shared_operator(subject) THEN RETURN NULL; END IF;
 IF new_title IS NULL OR char_length(new_title) NOT BETWEEN 1 AND 120 OR new_title<>btrim(new_title)
 OR new_brand IS NULL OR char_length(new_brand)>120 OR new_brand<>btrim(new_brand)
 OR new_title ~ '[[:cntrl:]]' OR new_brand ~ '[[:cntrl:]]' THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO p FROM catalog.shared_products WHERE id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF expected IS NULL OR expected<>p.revision THEN RETURN '409'::jsonb; END IF;
 IF EXISTS(SELECT FROM catalog.shared_variants WHERE product_id=target AND char_length(new_title)+char_length(label)+3>120)
 THEN RETURN '400'::jsonb; END IF;
 IF (p.title,p.brand)=(new_title,new_brand) THEN RETURN jsonb_build_object('revision',p.revision::text); END IF;
 UPDATE catalog.shared_products SET title=new_title,brand=new_brand,revision=revision+1 WHERE id=target;
 UPDATE catalog.store_items i SET revision=i.revision+1 FROM catalog.store_skus k
 JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
 JOIN catalog.products pr ON pr.id=v.product_id AND pr.store_id=v.store_id
 JOIN catalog.shared_variants sv ON sv.id=pr.shared_variant_id
 WHERE i.sku_id=k.id AND sv.product_id=target;
 INSERT INTO catalog.shared_catalogue_events(product_id,actor,action,details)
 VALUES(target,subject,'update_product',jsonb_build_object('title',new_title,'brand',new_brand));
 RETURN jsonb_build_object('revision',(p.revision+1)::text);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.update_shared_variant(subject uuid, target bigint, expected bigint, new_label text, attrs jsonb, code text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE v catalog.shared_variants%ROWTYPE; p catalog.shared_products%ROWTYPE; store bigint;
BEGIN
 IF NOT catalog.shared_operator(subject) THEN RETURN NULL; END IF;
 IF new_label IS NULL OR char_length(new_label) NOT BETWEEN 1 AND 120 OR new_label<>btrim(new_label)
 OR new_label ~ '[[:cntrl:]]' OR attrs IS NULL OR jsonb_typeof(attrs)<>'object' OR octet_length(attrs::text)>2048
 OR EXISTS(SELECT FROM jsonb_each(attrs) a WHERE jsonb_typeof(a.value) NOT IN ('string','number','boolean'))
 OR code IS NULL OR (code<>'' AND NOT catalog.valid_gtin(code)) THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO v FROM catalog.shared_variants WHERE id=target;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO p FROM catalog.shared_products WHERE id=v.product_id FOR UPDATE;
 SELECT * INTO v FROM catalog.shared_variants WHERE id=target FOR UPDATE;
 IF expected IS NULL OR expected<>p.revision THEN RETURN '409'::jsonb; END IF;
 IF char_length(p.title)+char_length(new_label)+3>120 THEN RETURN '400'::jsonb; END IF;
 IF (v.label,v.attributes,coalesce(v.gtin,''))=(new_label,attrs,code) THEN RETURN catalog.shared_variant_json(target); END IF;
 FOR store IN SELECT DISTINCT store_id FROM catalog.products WHERE shared_variant_id=target ORDER BY store_id LOOP
  PERFORM pg_advisory_xact_lock(hashtextextended('catalog.gtin:'||store::text,0));
  IF code<>'' AND EXISTS(SELECT FROM catalog.effective_sku_gtins g
   JOIN catalog.store_skus k ON k.id=g.sku_id
   JOIN catalog.variants sv ON sv.id=k.variant_id AND sv.store_id=k.store_id
   JOIN catalog.products sp ON sp.id=sv.product_id AND sp.store_id=sv.store_id
   WHERE g.store_id=store AND g.gtin=code AND sp.shared_variant_id IS DISTINCT FROM target)
  THEN RETURN '409'::jsonb; END IF;
 END LOOP;
 UPDATE catalog.shared_variants SET label=new_label,attributes=attrs,gtin=nullif(code,'') WHERE id=target;
 UPDATE catalog.shared_products SET revision=revision+1 WHERE id=p.id;
 UPDATE catalog.store_items i SET revision=i.revision+1 FROM catalog.store_skus k
 JOIN catalog.variants sv ON sv.id=k.variant_id AND sv.store_id=k.store_id
 JOIN catalog.products sp ON sp.id=sv.product_id AND sp.store_id=sv.store_id
 WHERE i.sku_id=k.id AND sp.shared_variant_id=target;
 INSERT INTO catalog.shared_catalogue_events(product_id,actor,action,details)
 VALUES(p.id,subject,'update_variant',catalog.shared_variant_json(target));
 RETURN catalog.shared_variant_json(target);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.update_variable_sale_offer(subject uuid, target_store bigint, target_item bigint, request_key uuid, expected_revision bigint, kind text, rate bigint, currency text, available boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint; s inventory.stock%ROWTYPE; i catalog.store_items%ROWTYPE;
 prior catalog.variable_offer_update_receipts%ROWTYPE; title text; result bigint; terms_revision bigint;
BEGIN
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
  OR expected_revision IS NULL OR expected_revision<1 OR kind IS NULL OR kind NOT IN ('mass','volume','length')
  OR rate IS NULL OR rate NOT BETWEEN 0 AND 9007199254740991 OR currency IS NULL OR currency !~ '^[A-Z]{3}$'
  OR available IS NULL THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.variable-update:'||request_key::text,0));
 SELECT m.person_id INTO actor FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE l.provider_subject=subject AND o.store_id=target_store FOR SHARE OF o,m,l,g;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT * INTO prior FROM catalog.variable_offer_update_receipts WHERE request_id=request_key;
 IF FOUND THEN
  IF (prior.actor_id,prior.store_id,prior.item_id,prior.expected_revision,prior.kind,prior.rate_minor,prior.currency,prior.available)
    IS DISTINCT FROM (actor,target_store,target_item,expected_revision,kind,rate,currency,available)
  THEN RETURN '409'::jsonb; END IF;
  RETURN jsonb_build_object('requestId',request_key,'storeId',target_store,'itemId',target_item,'revision',prior.result_revision::text);
 END IF;
 SELECT stock.* INTO s FROM inventory.stock stock JOIN catalog.store_items offer ON offer.stock_id=stock.id
 JOIN inventory.variable_sale_units v ON v.stock_id=stock.id AND v.kind=$6
 WHERE offer.store_id=target_store AND offer.id=target_item FOR UPDATE OF stock;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO STRICT i FROM catalog.store_items WHERE id=target_item AND store_id=target_store FOR UPDATE;
 SELECT revision INTO STRICT terms_revision FROM catalog.variable_offer_terms WHERE item_id=i.id;
 IF terms_revision<>expected_revision OR terms_revision=9223372036854775807
   OR i.revision=9223372036854775807 THEN RETURN '409'::jsonb; END IF;
 SELECT p.title INTO STRICT title FROM catalog.store_skus k
 JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
 JOIN catalog.effective_products p ON p.id=v.product_id AND p.store_id=v.store_id
 WHERE k.id=i.sku_id AND k.store_id=target_store;
 IF (i.price_minor,i.currency,i.available) IS NOT DISTINCT FROM (rate,currency,available) THEN
  result:=terms_revision;
 ELSE
  result:=catalog.update_item_legacy(subject,target_store,target_item,i.revision,title,s.unit,rate,currency,s.available_qty,available);
  IF result<=0 THEN RETURN '409'::jsonb; END IF;
  SELECT revision INTO STRICT result FROM catalog.variable_offer_terms WHERE item_id=i.id;
 END IF;
 INSERT INTO catalog.variable_offer_update_receipts VALUES
  (request_key,actor,target_store,target_item,expected_revision,kind,rate,currency,available,result);
 RETURN jsonb_build_object('requestId',request_key,'storeId',target_store,'itemId',target_item,'revision',result::text);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.valid_gtin(code text) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE STRICT
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE total integer:=0; i integer;
BEGIN
 IF char_length(code)<>14 OR code !~ '^[0-9]{14}$' OR code='00000000000000' THEN RETURN false; END IF;
 FOR i IN 1..14 LOOP
   total:=total+substring(code,i,1)::integer * CASE WHEN i%2=1 THEN 3 ELSE 1 END;
 END LOOP;
 RETURN total%10=0;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.valid_import_fixed_pack(input jsonb) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE m jsonb; size bigint; available bigint; rate bigint; suffix text;
BEGIN
 m:=input->'measurement';
 IF jsonb_typeof(m) IS DISTINCT FROM 'object'
  OR NOT m ?& ARRAY['kind','baseAmount','availableBase','rateMinor']
  OR m-ARRAY['kind','baseAmount','availableBase','rateMinor']<>'{}'::jsonb
  OR jsonb_typeof(m->'kind') IS DISTINCT FROM 'string'
  OR m->>'kind' NOT IN ('mass','volume','length')
  OR jsonb_typeof(m->'baseAmount') IS DISTINCT FROM 'number'
  OR jsonb_typeof(m->'availableBase') IS DISTINCT FROM 'number'
  OR jsonb_typeof(m->'rateMinor') IS DISTINCT FROM 'number'
  OR m->>'baseAmount' !~ '^[1-9][0-9]{0,15}$'
  OR m->>'availableBase' !~ '^(0|[1-9][0-9]{0,15})$'
  OR m->>'rateMinor' !~ '^(0|[1-9][0-9]{0,15})$'
  OR jsonb_typeof(input->'stockQty') IS DISTINCT FROM 'number'
  OR jsonb_typeof(input->'priceMinor') IS DISTINCT FROM 'number'
  OR input->>'stockQty' !~ '^(0|[1-9][0-9]{0,9})$'
  OR input->>'priceMinor' !~ '^(0|[1-9][0-9]{0,15})$'
 THEN RETURN false; END IF;
 size:=(m->>'baseAmount')::bigint;
 available:=(m->>'availableBase')::bigint;
 rate:=(m->>'rateMinor')::bigint;
 IF size>9007199254740991 OR available>9007199254740991 OR rate>9007199254740991
  OR available%size<>0 OR available/size>2147483647
  OR (input->>'stockQty')::numeric<>available/size
  OR (input->>'priceMinor')::numeric IS DISTINCT FROM catalog.measured_price_minor(rate,size)::numeric
 THEN RETURN false; END IF;
 suffix:=CASE m->>'kind' WHEN 'mass' THEN 'غ' WHEN 'volume' THEN 'مل' ELSE 'مم' END;
 RETURN (input->>'unit') IS NOT DISTINCT FROM ('عبوة '||size::text||' '||suffix);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.valid_offer_import_base_commands(commands jsonb) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE c jsonb; v jsonb; ids uuid[] := '{}'; variants bigint[] := '{}'; rid uuid; variant bigint;
BEGIN
 IF commands IS NULL OR jsonb_typeof(commands)<>'array' THEN RETURN false; END IF;
 IF jsonb_array_length(commands) NOT BETWEEN 1 AND 100 THEN RETURN false; END IF;
 FOR c IN SELECT value FROM jsonb_array_elements(commands) LOOP
  IF jsonb_typeof(c)<>'object' OR NOT c ?& ARRAY['title','input'] OR c-ARRAY['title','input']<>'{}'::jsonb
   OR jsonb_typeof(c->'title')<>'string' OR char_length(c->>'title') NOT BETWEEN 1 AND 245
   OR c->>'title' ~ '[[:cntrl:]]' THEN RETURN false; END IF;
  v:=c->'input';
  IF jsonb_typeof(v)<>'object' OR NOT v ?& ARRAY['requestId','variantId','unit','priceMinor','currency','stockQty','available']
   OR v-ARRAY['requestId','variantId','unit','priceMinor','currency','stockQty','available']<>'{}'::jsonb
   OR jsonb_typeof(v->'requestId')<>'string' OR v->>'requestId' !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
   OR jsonb_typeof(v->'variantId')<>'number' OR v->>'variantId' !~ '^[0-9]{1,16}$'
   OR jsonb_typeof(v->'priceMinor')<>'number' OR v->>'priceMinor' !~ '^[0-9]{1,16}$'
   OR jsonb_typeof(v->'stockQty')<>'number' OR v->>'stockQty' !~ '^[0-9]{1,10}$'
   OR jsonb_typeof(v->'unit')<>'string' OR char_length(v->>'unit') NOT BETWEEN 1 AND 40
   OR v->>'unit'<>btrim(v->>'unit') OR v->>'unit' ~ '[[:cntrl:]]'
   OR jsonb_typeof(v->'currency')<>'string' OR v->>'currency' !~ '^[A-Z]{3}$'
   OR jsonb_typeof(v->'available')<>'boolean' THEN RETURN false; END IF;
  rid:=(v->>'requestId')::uuid; variant:=(v->>'variantId')::bigint;
  IF rid='00000000-0000-0000-0000-000000000000'::uuid OR variant NOT BETWEEN 1 AND 9007199254740991
   OR (v->>'priceMinor')::bigint>9007199254740991 OR (v->>'stockQty')::bigint>2147483647
   OR rid=ANY(ids) OR variant=ANY(variants) THEN RETURN false; END IF;
  ids:=array_append(ids,rid); variants:=array_append(variants,variant);
 END LOOP;
 RETURN true;
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.valid_offer_import_commands(commands jsonb) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE c jsonb; target jsonb; normalized jsonb:='[]'; items bigint[]:='{}'; item bigint;
BEGIN
 IF commands IS NULL OR jsonb_typeof(commands)<>'array' THEN RETURN false; END IF;
 IF jsonb_array_length(commands) NOT BETWEEN 1 AND 100 THEN RETURN false; END IF;
 FOR c IN SELECT value FROM jsonb_array_elements(commands) LOOP
  IF jsonb_typeof(c)<>'object' THEN RETURN false; END IF;
  target:=c->'update';
  IF (c->'input') ? 'measurement' THEN
   IF target IS NOT NULL OR NOT catalog.valid_import_fixed_pack(c->'input') THEN RETURN false; END IF;
   c:=jsonb_set(c,'{input}',(c->'input')-'measurement');
  END IF;
  IF target IS NOT NULL THEN
   IF jsonb_typeof(target)<>'object' OR NOT target ?& ARRAY['itemId','title','revision']
    OR target-ARRAY['itemId','title','revision']<>'{}'::jsonb
    OR jsonb_typeof(target->'itemId')<>'number' OR target->>'itemId' !~ '^[0-9]{1,16}$'
    OR jsonb_typeof(target->'title')<>'string' OR char_length(target->>'title') NOT BETWEEN 1 AND 245
    OR target->>'title' ~ '[[:cntrl:]]' OR jsonb_typeof(target->'revision')<>'string'
    OR target->>'revision' !~ '^[1-9][0-9]{0,17}$' THEN RETURN false; END IF;
   item:=(target->>'itemId')::bigint;
   IF item NOT BETWEEN 1 AND 9007199254740991 OR item=ANY(items) THEN RETURN false; END IF;
   items:=array_append(items,item);
  END IF;
  normalized:=normalized||jsonb_build_array(c-'update');
 END LOOP;
 RETURN catalog.valid_offer_import_base_commands(normalized);
END;
$_$;
-- +goose StatementEnd
