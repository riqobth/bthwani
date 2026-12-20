-- +goose Up
-- Shared identities are administered by the catalogue. Existing Store products
-- remain private until an explicit new offer links to a shared variant.
CREATE TABLE catalog.shared_products (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 title text NOT NULL CHECK(char_length(title) BETWEEN 1 AND 120 AND title=btrim(title)),
 brand text NOT NULL DEFAULT '' CHECK(char_length(brand)<=120 AND brand=btrim(brand)),
 revision bigint NOT NULL DEFAULT 1 CHECK(revision>0)
);
CREATE TABLE catalog.shared_variants (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 product_id bigint NOT NULL REFERENCES catalog.shared_products(id),
 label text NOT NULL CHECK(char_length(label) BETWEEN 1 AND 120 AND label=btrim(label)),
 attributes jsonb NOT NULL DEFAULT '{}' CHECK(jsonb_typeof(attributes)='object' AND octet_length(attributes::text)<=2048),
 gtin text UNIQUE CHECK(gtin IS NULL OR catalog.valid_gtin(gtin)),
 UNIQUE(product_id,label)
);
CREATE UNIQUE INDEX shared_product_name ON catalog.shared_products(lower(title),lower(brand));
ALTER TABLE catalog.products
 ALTER COLUMN title DROP NOT NULL,
 ADD COLUMN shared_variant_id bigint REFERENCES catalog.shared_variants(id),
 ADD CONSTRAINT product_identity_scope CHECK((title IS NULL) <> (shared_variant_id IS NULL)),
 ADD CONSTRAINT store_shared_variant UNIQUE(store_id,shared_variant_id);
ALTER TABLE catalog.private_offer_intents
 ADD COLUMN creation_scope text NOT NULL DEFAULT 'private' CHECK(creation_scope IN ('private','shared'));
CREATE TABLE catalog.shared_catalogue_events (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 product_id bigint NOT NULL REFERENCES catalog.shared_products(id),
 actor uuid NOT NULL, action text NOT NULL, recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 details jsonb NOT NULL
);
REVOKE ALL ON catalog.shared_products,catalog.shared_variants,catalog.shared_catalogue_events FROM PUBLIC,scope_runtime;
CREATE VIEW catalog.effective_products AS
 SELECT p.id,p.store_id,coalesce(p.title,s.title||' · '||v.label) AS title,p.shared_variant_id
 FROM catalog.products p LEFT JOIN catalog.shared_variants v ON v.id=p.shared_variant_id
 LEFT JOIN catalog.shared_products s ON s.id=v.product_id;
REVOKE ALL ON catalog.effective_products FROM PUBLIC;
-- +goose StatementBegin
CREATE VIEW catalog.effective_sku_gtins AS
 SELECT sku_id,store_id,gtin FROM catalog.sku_gtins
 UNION ALL
 SELECT k.id,k.store_id,sv.gtin FROM catalog.store_skus k
 JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
 JOIN catalog.products p ON p.id=v.product_id AND p.store_id=v.store_id
 JOIN catalog.shared_variants sv ON sv.id=p.shared_variant_id
 WHERE sv.gtin IS NOT NULL;
-- +goose StatementEnd
CREATE OR REPLACE VIEW catalog.owner_items AS
    SELECT l.provider_subject, i.id, i.store_id, p.title, i.unit, i.price_minor, i.currency, s.available_qty AS stock_qty, i.available, i.revision, p.shared_variant_id
    FROM catalog.store_items i
    JOIN catalog.store_skus k ON k.id = i.sku_id AND k.store_id = i.store_id
    JOIN catalog.variants v ON v.id = k.variant_id AND v.store_id = k.store_id
    JOIN catalog.effective_products p ON p.id = v.product_id AND p.store_id = v.store_id
    JOIN inventory.stock s ON s.id = i.stock_id
    JOIN merchants.store_owners o ON o.store_id = i.store_id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id
    JOIN identity.store_access_grants g ON g.store_id = i.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL;

CREATE OR REPLACE VIEW catalog.public_store_items AS
    SELECT i.id, i.store_id, p.title, i.unit, i.price_minor, i.currency, s.available_qty AS stock_qty
    FROM catalog.store_items i
    JOIN catalog.store_skus k ON k.id = i.sku_id AND k.store_id = i.store_id
    JOIN catalog.variants v ON v.id = k.variant_id AND v.store_id = k.store_id
    JOIN catalog.effective_products p ON p.id = v.product_id AND p.store_id = v.store_id
    JOIN inventory.stock s ON s.id = i.stock_id
    JOIN merchants.store_drafts d ON d.store_id = i.store_id AND d.stage = 'published'
    JOIN merchants.store_owners o ON o.store_id = i.store_id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    WHERE i.available = true AND s.available_qty > 0;

-- +goose StatementBegin
CREATE FUNCTION catalog.shared_variant_json(target bigint) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('productId',p.id,'variantId',v.id,'title',p.title,'brand',p.brand,
  'label',v.label,'attributes',v.attributes,'gtin',coalesce(v.gtin,''),'revision',p.revision::text)
 FROM catalog.shared_variants v JOIN catalog.shared_products p ON p.id=v.product_id WHERE v.id=target;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION catalog.shared_operator(subject uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT EXISTS(SELECT FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
 WHERE l.provider_subject=subject AND o.state='active');
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION catalog.shared_store_access(subject uuid,target bigint) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT EXISTS(SELECT FROM merchants.store_owners o JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id JOIN identity.store_access_grants g
 ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE l.provider_subject=subject AND o.store_id=target);
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION catalog.shared_catalogue_page(subject uuid,target_store bigint,term text,after_id bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb;
BEGIN
 IF (target_store IS NULL AND NOT catalog.shared_operator(subject)) OR
    (target_store IS NOT NULL AND NOT catalog.shared_store_access(subject,target_store)) THEN RETURN NULL; END IF;
 IF term IS NULL OR char_length(term)>120 OR after_id IS NULL OR after_id<0 THEN RETURN NULL; END IF;
 SELECT coalesce(jsonb_agg(catalog.shared_variant_json(x.id) ORDER BY x.id),'[]'::jsonb) INTO result
 FROM (SELECT v.id FROM catalog.shared_variants v JOIN catalog.shared_products p ON p.id=v.product_id
 WHERE v.id>after_id AND (term='' OR strpos(lower(p.title||' '||p.brand||' '||v.label),lower(term))>0 OR v.gtin=term)
 ORDER BY v.id LIMIT 50) x;
 RETURN result;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION catalog.shared_variant_stores(subject uuid,target bigint,after_id bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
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
CREATE FUNCTION catalog.save_shared_product(subject uuid,target_product bigint,expected bigint,
 product_title text,product_brand text,variant_label text,attrs jsonb,code text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
CREATE FUNCTION catalog.update_shared_product(subject uuid,target bigint,expected bigint,new_title text,new_brand text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
CREATE FUNCTION catalog.update_shared_variant(subject uuid,target bigint,expected bigint,new_label text,attrs jsonb,code text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
CREATE OR REPLACE FUNCTION catalog.create_item(
    subject uuid,
    target_store bigint,
    request_key uuid,
    item_title text,
    item_unit text,
    item_price bigint,
    item_currency text,
    item_stock integer,
    item_available boolean
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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
CREATE OR REPLACE FUNCTION catalog.update_item(
    subject uuid,
    target_store bigint,
    target_item bigint,
    expected bigint,
    item_title text,
    item_unit text,
    item_price bigint,
    item_currency text,
    item_stock integer,
    item_available boolean
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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
    IF EXISTS(SELECT FROM catalog.store_skus k JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
      JOIN catalog.products p ON p.id=v.product_id AND p.store_id=v.store_id
      WHERE k.id=current_item.sku_id AND p.shared_variant_id IS NOT NULL) AND item_title<>current_title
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

    -- A shared stock's unit cannot be changed by a single offer editor.
    IF item_unit <> current_item.unit THEN
        IF EXISTS (SELECT FROM catalog.store_items WHERE stock_id=current_item.stock_id AND id<>target_item)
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
    PERFORM catalog.rename_private_product(current_item.sku_id, target_store, item_title);
    PERFORM inventory.recount_available(current_item.stock_id, item_unit, item_stock);
    PERFORM catalog.bump_stock_offer_revisions(current_item.stock_id);
    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.create_order_on_stock(
    subject uuid,
    target_store bigint,
    request_key uuid,
    item_ids bigint[],
    quantities integer[],
    req_handover_method text,
    req_service_area_id bigint,
    req_delivery_address text,
    req_recipient_name text,
    req_stock_branch uuid
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    person bigint;
    existing_order RECORD;
    store_accepting boolean;
    pickup_ok boolean;
    delivery_ok boolean;
    schedule_is_enabled boolean;
    snap_city_name text;
    snap_area_name text;
    matched_count integer;
    currency_count integer;
    order_currency text;
    computed_total numeric;
    final_total bigint;
    result bigint;
BEGIN
    IF item_ids IS NULL OR quantities IS NULL OR
       cardinality(item_ids) < 1 OR cardinality(item_ids) > 50 OR
       cardinality(item_ids) <> cardinality(quantities) THEN
        RETURN -2;
    END IF;

    IF EXISTS (
        SELECT 1 FROM unnest(item_ids, quantities) AS r(item_id, qty)
        WHERE r.item_id IS NULL OR r.item_id < 1 OR r.item_id > 9007199254740991 OR
              r.qty IS NULL OR r.qty < 1 OR r.qty > 10000
    ) THEN
        RETURN -2;
    END IF;

    IF (SELECT count(DISTINCT x) FROM unnest(item_ids) AS x) <> cardinality(item_ids) THEN
        RETURN -2;
    END IF;

    IF req_handover_method IS NOT NULL AND req_handover_method NOT IN ('pickup', 'delivery') THEN
        RETURN -2;
    END IF;

    IF req_handover_method = 'delivery' THEN
        IF req_service_area_id IS NULL OR req_service_area_id < 1 OR req_service_area_id > 9007199254740991 OR
           req_delivery_address IS NULL OR char_length(req_delivery_address) NOT BETWEEN 1 AND 240 OR
           btrim(req_delivery_address) <> req_delivery_address OR req_delivery_address ~ '[[:cntrl:]]' OR
           req_recipient_name IS NULL OR char_length(req_recipient_name) NOT BETWEEN 1 AND 100 OR
           btrim(req_recipient_name) <> req_recipient_name OR req_recipient_name ~ '[[:cntrl:]]' THEN
            RETURN -2;
        END IF;
    ELSIF req_service_area_id IS NOT NULL OR req_delivery_address IS NOT NULL OR req_recipient_name IS NOT NULL THEN
        RETURN -2;
    END IF;

    SELECT l.person_id INTO person
    FROM identity.identity_links l
    JOIN identity.people p ON p.id = l.person_id
    WHERE l.provider_subject = subject
    FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RETURN -4; END IF;

    SELECT o.id, o.customer_person_id, o.store_id, o.handover_method,
           o.delivery_service_area_id, o.delivery_address, o.recipient_name
    INTO existing_order
    FROM commerce.orders o
    WHERE o.request_id = request_key
    FOR SHARE;
    IF FOUND THEN
        IF existing_order.customer_person_id = person AND existing_order.store_id = target_store AND
           existing_order.handover_method IS NOT DISTINCT FROM req_handover_method AND
           existing_order.delivery_service_area_id IS NOT DISTINCT FROM req_service_area_id AND
           existing_order.delivery_address IS NOT DISTINCT FROM req_delivery_address AND
           existing_order.recipient_name IS NOT DISTINCT FROM req_recipient_name AND
           NOT EXISTS (
               SELECT 1 FROM (
                   SELECT item_id, quantity FROM commerce.order_items WHERE order_id = existing_order.id
               ) AS a
               FULL OUTER JOIN (
                   SELECT r.item_id, r.qty AS quantity FROM unnest(item_ids, quantities) AS r(item_id, qty)
               ) AS b
               ON a.item_id = b.item_id AND a.quantity = b.quantity
               WHERE a.item_id IS NULL OR b.item_id IS NULL
           )
        THEN
            RETURN existing_order.id;
        END IF;
        RETURN -1;
    END IF;

    SELECT a.accepting_orders, a.pickup_enabled, a.delivery_enabled, a.schedule_enabled
    INTO store_accepting, pickup_ok, delivery_ok, schedule_is_enabled
    FROM merchants.store_drafts d
    JOIN merchants.store_owners so ON so.store_id = d.store_id
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
    JOIN merchants.store_availability a ON a.store_id = d.store_id
    WHERE d.store_id = target_store AND d.stage = 'published'
    FOR SHARE OF d, a, m;
    IF NOT FOUND THEN RETURN 0; END IF;
    IF NOT store_accepting THEN RETURN -6; END IF;
    IF schedule_is_enabled AND NOT merchants.store_schedule_open(target_store, now()) THEN RETURN -6; END IF;
    -- Legacy callers may omit the method only where pickup is available.
    -- An order without a reviewed destination cannot enter dispatch.
    IF NOT pickup_ok AND req_handover_method IS DISTINCT FROM 'delivery' THEN RETURN -6; END IF;
    IF req_handover_method = 'delivery' THEN
        IF NOT delivery_ok THEN RETURN -6; END IF;
        SELECT c.name, sa.name INTO snap_city_name, snap_area_name
        FROM merchants.store_service_areas ssa
        JOIN geography.service_areas sa ON sa.id = ssa.service_area_id AND sa.active
        JOIN geography.cities c ON c.id = sa.city_id AND c.active
        WHERE ssa.store_id = target_store AND ssa.service_area_id = req_service_area_id
        FOR SHARE OF ssa, sa, c;
        IF NOT FOUND THEN RETURN -6; END IF;
    END IF;

    -- Lock distinct stock identities in stable order, before locking offers.
    PERFORM s.id FROM inventory.stock s
    WHERE s.id IN (SELECT i.stock_id FROM catalog.store_items i
                   WHERE i.store_id=target_store AND i.id=ANY(item_ids))
    ORDER BY s.id FOR UPDATE OF s;
    IF req_stock_branch IS NOT NULL THEN
        PERFORM s.id FROM inventory.stock s
        WHERE s.branch_store_id=target_store AND s.branch_id=req_stock_branch AND s.parent_stock_id IN
          (SELECT i.stock_id FROM catalog.store_items i WHERE i.store_id=target_store AND i.id=ANY(item_ids))
        ORDER BY s.id FOR UPDATE OF s;
    END IF;
    PERFORM i.id
    FROM catalog.store_items i
    JOIN unnest(item_ids) AS r(item_id) ON r.item_id = i.id
    WHERE i.store_id = target_store
    ORDER BY i.id
    FOR UPDATE OF i;

    SELECT count(*)::integer,
           count(DISTINCT i.currency)::integer,
           MIN(i.currency),
           COALESCE(SUM(i.price_minor::numeric * r.qty::numeric), 0)
    INTO matched_count, currency_count, order_currency, computed_total
    FROM unnest(item_ids, quantities) AS r(item_id, qty)
    JOIN catalog.store_items i ON i.id = r.item_id AND i.store_id = target_store
    WHERE i.available = true;

    IF matched_count <> cardinality(item_ids) OR currency_count <> 1 OR
       computed_total < 0 OR computed_total > 9007199254740991 THEN
        RETURN -3;
    END IF;
    IF EXISTS (
        SELECT 1 FROM (
            SELECT CASE WHEN req_stock_branch IS NULL THEN i.stock_id ELSE located.id END AS resolved, SUM(r.qty) AS demanded
            FROM unnest(item_ids,quantities) AS r(item_id,qty)
            JOIN catalog.store_items i ON i.id=r.item_id AND i.store_id=target_store
            LEFT JOIN inventory.stock located ON located.parent_stock_id=i.stock_id
                AND located.branch_store_id=target_store AND located.branch_id=req_stock_branch
            GROUP BY 1
        ) d LEFT JOIN inventory.stock s ON s.id=d.resolved
        WHERE s.id IS NULL OR d.demanded>s.available_qty
    ) THEN RETURN -3; END IF;
    -- A zero total cannot fund a delivery hold. Its only method must
    -- be available at checkout, under the same Store lock as ordering.
    IF computed_total = 0 AND (NOT pickup_ok OR req_handover_method = 'delivery') THEN RETURN -6; END IF;
    final_total := computed_total::bigint;

    LOOP
        INSERT INTO commerce.orders (
            id, request_id, customer_person_id, store_id, status, currency, total_minor,
            handover_method, delivery_service_area_id, delivery_city_name,
            delivery_service_area_name, delivery_address, recipient_name
        )
        VALUES (
            nextval('commerce.order_ids'), request_key, person, target_store, 'pending', order_currency, final_total,
            req_handover_method, req_service_area_id, snap_city_name,
            snap_area_name, req_delivery_address, req_recipient_name
        )
        ON CONFLICT (id) DO NOTHING RETURNING id INTO result;
        EXIT WHEN FOUND;
    END LOOP;

    INSERT INTO commerce.order_items (order_id, item_id, catalog_stock_id, stock_id, title, unit, unit_price_minor, quantity, line_total_minor)
    SELECT result, i.id, i.stock_id, CASE WHEN req_stock_branch IS NULL THEN i.stock_id ELSE located.id END, p.title, i.unit, i.price_minor, r.qty, (i.price_minor::numeric * r.qty::numeric)::bigint
    FROM unnest(item_ids, quantities) AS r(item_id, qty)
    JOIN catalog.store_items i ON i.id = r.item_id AND i.store_id = target_store
    LEFT JOIN inventory.stock located ON located.parent_stock_id=i.stock_id
        AND located.branch_store_id=target_store AND located.branch_id=req_stock_branch
    JOIN catalog.store_skus k ON k.id = i.sku_id AND k.store_id = i.store_id
    JOIN catalog.variants v ON v.id = k.variant_id AND v.store_id = k.store_id
    JOIN catalog.effective_products p ON p.id = v.product_id AND p.store_id = v.store_id
    ORDER BY i.id;

    PERFORM inventory.reserve(result,d.stock_id,d.unit,d.quantity)
    FROM (SELECT stock_id,min(unit) AS unit,sum(quantity)::integer AS quantity
          FROM commerce.order_items WHERE order_id=result GROUP BY stock_id) d
    ORDER BY d.stock_id;
    PERFORM catalog.bump_stock_offer_revisions(d.stock_id)
    FROM (SELECT DISTINCT catalog_stock_id AS stock_id FROM commerce.order_items WHERE order_id=result) d
    ORDER BY d.stock_id;
    PERFORM finance.capture_preview_order_terms(result);
    RETURN result;
EXCEPTION WHEN SQLSTATE 'BT001' THEN
    RETURN -3;
WHEN unique_violation THEN
    RETURN -1;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.public_gtin_catalogue(target bigint, code text, include_pickup boolean)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT coalesce(jsonb_agg(
        jsonb_build_object('id',i.id,'storeId',i.store_id,'title',p.title,'unit',i.unit,
            'priceMinor',i.price_minor,'currency',i.currency,
            'stockQty',CASE WHEN include_pickup THEN greatest(s.available_qty,b.max_qty) ELSE s.available_qty END)
        || CASE WHEN include_pickup THEN jsonb_build_object('centralStockQty',s.available_qty,
            'pickupStock',coalesce(b.balances,'[]'::jsonb)) ELSE '{}'::jsonb END
        ORDER BY i.id), '[]'::jsonb)
    FROM catalog.effective_sku_gtins g
    JOIN catalog.store_skus k ON k.id=g.sku_id AND k.store_id=g.store_id
    JOIN catalog.store_items i ON i.sku_id=k.id AND i.store_id=k.store_id AND i.available
    JOIN merchants.direct_stores store ON store.id=i.store_id
    JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
    JOIN catalog.effective_products p ON p.id=v.product_id AND p.store_id=v.store_id
    JOIN inventory.stock s ON s.id=i.stock_id
    CROSS JOIN LATERAL (
        SELECT max(located.available_qty) AS max_qty,
            jsonb_agg(jsonb_build_object('branchId',located.branch_id,'stockQty',located.available_qty)
                      ORDER BY located.branch_id) AS balances
        FROM inventory.stock located
        JOIN merchants.available_pickup_branches pub ON pub.store_id=located.branch_store_id AND pub.id=located.branch_id
        WHERE include_pickup AND store.pickup_enabled AND located.parent_stock_id=s.id AND located.available_qty>0
    ) b
    WHERE g.store_id=target AND g.gtin=code AND catalog.valid_gtin(code)
      AND (CASE WHEN include_pickup THEN greatest(s.available_qty,b.max_qty) ELSE s.available_qty END)>0;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.public_catalogue_with_pickup(target bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT coalesce(jsonb_agg(jsonb_build_object('id',i.id,'storeId',i.store_id,'title',p.title,
        'unit',i.unit,'priceMinor',i.price_minor,'currency',i.currency,
        'stockQty',greatest(s.available_qty,b.max_qty),'centralStockQty',s.available_qty,
        'pickupStock',coalesce(b.balances,'[]'::jsonb)) ORDER BY i.id),'[]'::jsonb)
    FROM merchants.direct_stores store
    JOIN catalog.store_items i ON i.store_id=store.id AND i.available
    JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
    JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
    JOIN catalog.effective_products p ON p.id=v.product_id AND p.store_id=v.store_id
    JOIN inventory.stock s ON s.id=i.stock_id
    CROSS JOIN LATERAL (
      SELECT max(located.available_qty) AS max_qty,
        jsonb_agg(jsonb_build_object('branchId',located.branch_id,'stockQty',located.available_qty)
                  ORDER BY located.branch_id) AS balances
      FROM inventory.stock located
      JOIN merchants.available_pickup_branches pub ON pub.store_id=located.branch_store_id AND pub.id=located.branch_id
      WHERE store.pickup_enabled AND located.parent_stock_id=s.id AND located.available_qty>0
    ) b
    WHERE store.id=target AND greatest(s.available_qty,b.max_qty)>0;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.public_catalogue_page(target bigint, after_id bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT coalesce(jsonb_agg(page.item ORDER BY page.id),'[]'::jsonb)
    FROM (
      SELECT i.id,jsonb_build_object('id',i.id,'storeId',i.store_id,'title',p.title,
        'unit',i.unit,'priceMinor',i.price_minor,'currency',i.currency,
        'stockQty',greatest(s.available_qty,b.max_qty),'centralStockQty',s.available_qty,
        'pickupStock',coalesce(b.balances,'[]'::jsonb)) AS item
      FROM merchants.direct_stores store
      JOIN catalog.store_items i ON i.store_id=store.id AND i.available
      JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
      JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
      JOIN catalog.effective_products p ON p.id=v.product_id AND p.store_id=v.store_id
      JOIN inventory.stock s ON s.id=i.stock_id
      CROSS JOIN LATERAL (
        SELECT max(located.available_qty) AS max_qty,
          jsonb_agg(jsonb_build_object('branchId',located.branch_id,'stockQty',located.available_qty)
                    ORDER BY located.branch_id) AS balances
        FROM inventory.stock located
        JOIN merchants.available_pickup_branches pub ON pub.store_id=located.branch_store_id AND pub.id=located.branch_id
        WHERE store.pickup_enabled AND located.parent_stock_id=s.id AND located.available_qty>0
      ) b
      WHERE store.id=target AND i.id>after_id AND greatest(s.available_qty,b.max_qty)>0
      ORDER BY i.id LIMIT 24
    ) page;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.rename_private_product(target_sku uuid,target_store bigint,product_title text)
RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog AS $$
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
CREATE OR REPLACE FUNCTION catalog.owner_gtin(subject uuid,target_store bigint,target_item bigint)
RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT coalesce(g.gtin,'') FROM catalog.owner_items o
 JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
 LEFT JOIN catalog.effective_sku_gtins g ON g.sku_id=i.sku_id
 WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id=target_item;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.owner_gtin_items(subject uuid,target_store bigint,code text)
RETURNS TABLE(item_id bigint) LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT o.id FROM catalog.owner_items o JOIN catalog.store_items i ON i.id=o.id
 JOIN catalog.effective_sku_gtins g ON g.sku_id=i.sku_id AND g.store_id=o.store_id
 WHERE o.provider_subject=subject AND o.store_id=target_store AND g.gtin=code ORDER BY o.id;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.set_owner_gtin(subject uuid,target_store bigint,target_item bigint,expected text,next_code text)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
CREATE FUNCTION catalog.create_shared_catalogue_offer(subject uuid,target_store bigint,variant bigint,
 request_key uuid,unit text,price bigint,currency text,quantity integer,available boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE merchant bigint; title text; code text; result bigint; prior bigint; intent record; sku uuid;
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
 SELECT i.id,p.shared_variant_id AS variant_id,e.* INTO intent FROM catalog.store_items i
 JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
 JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
 JOIN catalog.products p ON p.id=v.product_id AND p.store_id=v.store_id
 LEFT JOIN catalog.private_offer_intents e ON e.offer_id=i.id WHERE i.request_id=request_key AND i.store_id=target_store;
 IF FOUND THEN
  IF intent.creation_scope IS DISTINCT FROM 'shared' OR intent.variant_id IS DISTINCT FROM variant OR
   (intent.unit,intent.price_minor,intent.currency,intent.stock_qty,intent.available)
   IS DISTINCT FROM (unit,price,currency,quantity,available) THEN RETURN '409'::jsonb; END IF;
  RETURN jsonb_build_object('storeId',target_store,'itemId',intent.id,'variantId',variant,'requestId',request_key);
 END IF;
 SELECT p.title||' · '||v.label,v.gtin INTO title,code FROM catalog.shared_variants v JOIN catalog.shared_products p ON p.id=v.product_id
 WHERE v.id=variant FOR SHARE OF v,p;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('catalog.gtin:'||target_store::text,0));
 IF EXISTS(SELECT FROM catalog.products WHERE store_id=target_store AND shared_variant_id=variant)
 OR (code IS NOT NULL AND EXISTS(SELECT FROM catalog.effective_sku_gtins WHERE store_id=target_store AND gtin=code))
 THEN RETURN '409'::jsonb; END IF;
 result:=catalog.create_item(subject,target_store,request_key,title,unit,price,currency,quantity,available);
 IF result<=0 THEN RETURN '409'::jsonb; END IF;
 SELECT sku_id INTO sku FROM catalog.store_items WHERE id=result;
 UPDATE catalog.products p SET title=NULL,shared_variant_id=variant
 FROM catalog.store_skus k JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
 WHERE k.id=sku AND p.id=v.product_id AND p.store_id=target_store;
 IF NOT FOUND THEN RAISE EXCEPTION 'Missing Store product'; END IF;
 UPDATE catalog.private_offer_intents SET creation_scope='shared' WHERE offer_id=result;
 RETURN jsonb_build_object('storeId',target_store,'itemId',result,'variantId',variant,'requestId',request_key);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION catalog.link_shared_identity(subject uuid,target_store bigint,target_item bigint,variant bigint,expected bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
CREATE OR REPLACE FUNCTION catalog.owner_private_creation(subject uuid,target_store bigint,request_key uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('storeId',i.store_id,'itemId',i.id,'requestId',i.request_id,
  'title',e.title,'unit',e.unit,'priceMinor',e.price_minor,'currency',e.currency,
  'stockQty',e.stock_qty,'available',e.available)
 FROM catalog.store_items i JOIN catalog.private_offer_intents e ON e.offer_id=i.id AND e.creation_scope='private'
 JOIN catalog.owner_items o ON o.id=i.id AND o.store_id=i.store_id
 WHERE o.provider_subject=subject AND i.store_id=target_store AND i.request_id=request_key LIMIT 1;
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION catalog.shared_variant_json(bigint),catalog.shared_operator(uuid),catalog.shared_store_access(uuid,bigint),
 catalog.shared_catalogue_page(uuid,bigint,text,bigint),catalog.shared_variant_stores(uuid,bigint,bigint),catalog.save_shared_product(uuid,bigint,bigint,text,text,text,jsonb,text),
 catalog.update_shared_product(uuid,bigint,bigint,text,text),catalog.update_shared_variant(uuid,bigint,bigint,text,jsonb,text),catalog.link_shared_identity(uuid,bigint,bigint,bigint,bigint),catalog.create_shared_catalogue_offer(uuid,bigint,bigint,uuid,text,bigint,text,integer,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.shared_catalogue_page(uuid,bigint,text,bigint),
 catalog.shared_variant_stores(uuid,bigint,bigint),
 catalog.save_shared_product(uuid,bigint,bigint,text,text,text,jsonb,text),
 catalog.update_shared_product(uuid,bigint,bigint,text,text),
 catalog.update_shared_variant(uuid,bigint,bigint,text,jsonb,text),
 catalog.link_shared_identity(uuid,bigint,bigint,bigint,bigint),
 catalog.create_shared_catalogue_offer(uuid,bigint,bigint,uuid,text,bigint,text,integer,boolean) TO scope_runtime;
-- +goose Down
-- Shared identities and Store links are preserved for forward recovery.
