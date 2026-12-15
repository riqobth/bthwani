-- +goose Up
-- Preserve existing private item semantics while separating Product, Variant,
-- Store SKU and Offer identities. Do not infer shared products or barcodes.
-- One private variant/SKU/offer per legacy item in this increment; sharing
-- requires explicit future commands and authorization. Title has one owner.
CREATE TABLE catalog.products (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    store_id bigint NOT NULL REFERENCES merchants.store_owners(store_id),
    title text NOT NULL CHECK (char_length(title) BETWEEN 1 AND 120),
    UNIQUE (id, store_id)
);
CREATE TABLE catalog.variants (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    product_id uuid NOT NULL UNIQUE,
    store_id bigint NOT NULL,
    UNIQUE (id, store_id),
    FOREIGN KEY (product_id, store_id) REFERENCES catalog.products(id, store_id)
);
CREATE TABLE catalog.store_skus (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    variant_id uuid NOT NULL UNIQUE,
    store_id bigint NOT NULL,
    UNIQUE (id, store_id),
    FOREIGN KEY (variant_id, store_id) REFERENCES catalog.variants(id, store_id)
);
-- Private owner operation, used only by the existing authorized item command
-- and the migration. No public lookup or cross-store assignment.
-- +goose StatementBegin
CREATE FUNCTION catalog.initialize_private_sku(target_store bigint, product_title text)
RETURNS uuid LANGUAGE plpgsql SET search_path = pg_catalog AS $$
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
REVOKE ALL ON FUNCTION catalog.initialize_private_sku(bigint,text) FROM PUBLIC;
ALTER TABLE catalog.store_items ADD COLUMN sku_id uuid;
-- +goose StatementBegin
DO $$
DECLARE existing RECORD;
BEGIN
    FOR existing IN SELECT id, store_id, title FROM catalog.store_items ORDER BY id LOOP
        UPDATE catalog.store_items SET sku_id = catalog.initialize_private_sku(existing.store_id, existing.title)
        WHERE id = existing.id;
    END LOOP;
END;
$$;
-- +goose StatementEnd
ALTER TABLE catalog.store_items ALTER COLUMN sku_id SET NOT NULL;
ALTER TABLE catalog.store_items ADD CONSTRAINT store_item_private_sku UNIQUE (sku_id);
ALTER TABLE catalog.store_items ADD CONSTRAINT store_item_sku_scope
    FOREIGN KEY (sku_id, store_id) REFERENCES catalog.store_skus(id, store_id);

-- Only the existing private SKU's product may be renamed. The offer lock
-- serializes the current compatibility command with checkout and other edits.
-- +goose StatementBegin
CREATE FUNCTION catalog.rename_private_product(target_sku uuid, target_store bigint, product_title text)
RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
    UPDATE catalog.products p SET title = product_title
    FROM catalog.store_skus k JOIN catalog.variants v ON v.id = k.variant_id AND v.store_id = k.store_id
    WHERE k.id = target_sku AND k.store_id = target_store AND p.id = v.product_id AND p.store_id = v.store_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'Missing private product'; END IF;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.rename_private_product(uuid,bigint,text) FROM PUBLIC;

CREATE OR REPLACE VIEW catalog.owner_items AS
    SELECT l.provider_subject, i.id, i.store_id, p.title, i.unit, i.price_minor, i.currency, s.available_qty AS stock_qty, i.available, i.revision
    FROM catalog.store_items i
    JOIN catalog.store_skus k ON k.id = i.sku_id AND k.store_id = i.store_id
    JOIN catalog.variants v ON v.id = k.variant_id AND v.store_id = k.store_id
    JOIN catalog.products p ON p.id = v.product_id AND p.store_id = v.store_id
    JOIN inventory.stock s ON s.offer_id = i.id
    JOIN merchants.store_owners o ON o.store_id = i.store_id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id
    JOIN identity.store_access_grants g ON g.store_id = i.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL;

CREATE OR REPLACE VIEW catalog.public_store_items AS
    SELECT i.id, i.store_id, p.title, i.unit, i.price_minor, i.currency, s.available_qty AS stock_qty
    FROM catalog.store_items i
    JOIN catalog.store_skus k ON k.id = i.sku_id AND k.store_id = i.store_id
    JOIN catalog.variants v ON v.id = k.variant_id AND v.store_id = k.store_id
    JOIN catalog.products p ON p.id = v.product_id AND p.store_id = v.store_id
    JOIN inventory.stock s ON s.offer_id = i.id
    JOIN merchants.store_drafts d ON d.store_id = i.store_id AND d.stage = 'published'
    JOIN merchants.store_owners o ON o.store_id = i.store_id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    WHERE i.available = true AND s.available_qty > 0;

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
BEGIN
    SELECT m.id INTO merchant
    FROM merchants.store_owners o
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id
    JOIN identity.store_access_grants g ON g.store_id = o.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
    WHERE l.provider_subject = subject AND o.store_id = target_store
    FOR UPDATE OF m FOR SHARE OF o, l, g;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT i.id INTO result
    FROM catalog.store_items i
    JOIN catalog.store_skus k ON k.id = i.sku_id AND k.store_id = i.store_id
    JOIN catalog.variants v ON v.id = k.variant_id AND v.store_id = k.store_id
    JOIN catalog.products p ON p.id = v.product_id AND p.store_id = v.store_id
    JOIN inventory.stock s ON s.offer_id = i.id
    WHERE i.request_id = request_key
      AND i.store_id = target_store
      AND (p.title, i.unit, i.price_minor, i.currency, s.available_qty, i.available)
          = (item_title, item_unit, item_price, item_currency, item_stock, item_available);
    IF FOUND THEN RETURN result; END IF;

    IF EXISTS (SELECT 1 FROM catalog.store_items WHERE request_id = request_key) THEN
        RETURN -1;
    END IF;

    new_sku := catalog.initialize_private_sku(target_store, item_title);
    LOOP
        INSERT INTO catalog.store_items (id, store_id, request_id, sku_id, unit, price_minor, currency, available)
        VALUES (nextval('catalog.item_ids'), target_store, request_key, new_sku, item_unit, item_price, item_currency, item_available)
        ON CONFLICT (id) DO NOTHING RETURNING id INTO result;
        EXIT WHEN FOUND;
    END LOOP;
    PERFORM inventory.initialize_available(result, item_stock);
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
    SELECT i.* INTO current_item
    FROM catalog.store_items i
    JOIN merchants.store_owners o ON o.store_id = i.store_id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id
    JOIN identity.store_access_grants g ON g.store_id = i.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
    WHERE l.provider_subject = subject AND i.store_id = target_store AND i.id = target_item
    FOR UPDATE OF i;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT available_qty INTO STRICT current_stock FROM inventory.stock WHERE offer_id = target_item;
    SELECT p.title INTO STRICT current_title
    FROM catalog.store_items i
    JOIN catalog.store_skus k ON k.id = i.sku_id AND k.store_id = i.store_id
    JOIN catalog.variants v ON v.id = k.variant_id AND v.store_id = k.store_id
    JOIN catalog.products p ON p.id = v.product_id AND p.store_id = v.store_id
    WHERE i.id = target_item;
    IF current_item.revision <> expected THEN
        IF current_item.revision - 1 = expected AND
           (current_title, current_item.unit, current_item.price_minor, current_item.currency, current_stock, current_item.available)
            = (item_title, item_unit, item_price, item_currency, item_stock, item_available)
        THEN
            RETURN current_item.revision;
        END IF;
        RETURN -1;
    END IF;

    UPDATE catalog.store_items
    SET unit = item_unit,
        price_minor = item_price,
        currency = item_currency,
        available = item_available,
        revision = revision + 1
    WHERE id = target_item;
    PERFORM catalog.rename_private_product(current_item.sku_id, target_store, item_title);
    PERFORM inventory.set_available(target_item, item_stock);
    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.create_order(
    subject uuid,
    target_store bigint,
    request_key uuid,
    item_ids bigint[],
    quantities integer[]
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    person bigint;
    existing_order RECORD;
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

    SELECT l.person_id INTO person
    FROM identity.identity_links l
    JOIN identity.people p ON p.id = l.person_id
    WHERE l.provider_subject = subject
    FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RETURN -4; END IF;

    SELECT o.id, o.customer_person_id, o.store_id INTO existing_order
    FROM commerce.orders o
    WHERE o.request_id = request_key
    FOR SHARE;
    IF FOUND THEN
        IF existing_order.customer_person_id = person AND existing_order.store_id = target_store AND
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

    PERFORM 1
    FROM merchants.store_drafts d
    JOIN merchants.store_owners so ON so.store_id = d.store_id
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
    WHERE d.store_id = target_store AND d.stage = 'published'
    FOR SHARE OF d, m;
    IF NOT FOUND THEN RETURN 0; END IF;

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
    JOIN inventory.stock s ON s.offer_id = i.id
    WHERE i.available = true AND s.available_qty >= r.qty;

    IF matched_count <> cardinality(item_ids) OR currency_count <> 1 OR
       computed_total < 1 OR computed_total > 9007199254740991 THEN
        RETURN -3;
    END IF;
    final_total := computed_total::bigint;

    PERFORM inventory.adjust_available(r.item_id, -r.qty)
    FROM unnest(item_ids, quantities) AS r(item_id, qty)
    ORDER BY r.item_id;
    PERFORM catalog.bump_offer_revision(r.item_id)
    FROM unnest(item_ids) AS r(item_id)
    ORDER BY r.item_id;

    LOOP
        INSERT INTO commerce.orders (id, request_id, customer_person_id, store_id, status, currency, total_minor)
        VALUES (nextval('commerce.order_ids'), request_key, person, target_store, 'pending', order_currency, final_total)
        ON CONFLICT (id) DO NOTHING RETURNING id INTO result;
        EXIT WHEN FOUND;
    END LOOP;

    INSERT INTO commerce.order_items (order_id, item_id, title, unit, unit_price_minor, quantity, line_total_minor)
    SELECT result, i.id, p.title, i.unit, i.price_minor, r.qty, (i.price_minor::numeric * r.qty::numeric)::bigint
    FROM unnest(item_ids, quantities) AS r(item_id, qty)
    JOIN catalog.store_items i ON i.id = r.item_id AND i.store_id = target_store
    JOIN catalog.store_skus k ON k.id = i.sku_id AND k.store_id = i.store_id
    JOIN catalog.variants v ON v.id = k.variant_id AND v.store_id = k.store_id
    JOIN catalog.products p ON p.id = v.product_id AND p.store_id = v.store_id
    ORDER BY i.id;

    PERFORM finance.capture_preview_order_terms(result);
    RETURN result;
EXCEPTION WHEN SQLSTATE 'BT001' THEN
    RETURN -3;
WHEN unique_violation THEN
    RETURN -1;
END;
$$;
-- +goose StatementEnd

ALTER TABLE catalog.store_items DROP COLUMN title;
