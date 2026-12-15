-- +goose Up
-- One independent available-stock identity per existing private SKU.
-- No inference or merging of historical balances. Offers may reference the
-- same stock only for the same SKU and exact unit; no public linking command.
-- The order line records its stock identity before the atomic debit.
ALTER TABLE inventory.stock ADD COLUMN id uuid NOT NULL DEFAULT gen_random_uuid();
ALTER TABLE inventory.stock ADD COLUMN sku_id uuid;
ALTER TABLE inventory.stock ADD COLUMN unit text;
UPDATE inventory.stock s SET sku_id=i.sku_id, unit=i.unit
FROM catalog.store_items i WHERE i.id=s.offer_id;
ALTER TABLE inventory.stock ALTER COLUMN sku_id SET NOT NULL;
ALTER TABLE inventory.stock ALTER COLUMN unit SET NOT NULL;
ALTER TABLE inventory.stock ADD CONSTRAINT stock_unit_valid CHECK (char_length(unit) BETWEEN 1 AND 40);
ALTER TABLE inventory.stock ADD CONSTRAINT stock_sku_scope FOREIGN KEY (sku_id) REFERENCES catalog.store_skus(id);
ALTER TABLE inventory.stock ADD CONSTRAINT stock_one_per_sku UNIQUE (sku_id);
ALTER TABLE inventory.stock ADD CONSTRAINT stock_offer_basis UNIQUE (id, sku_id, unit);
ALTER TABLE catalog.store_items ADD COLUMN stock_id uuid;
UPDATE catalog.store_items i SET stock_id=s.id FROM inventory.stock s WHERE s.offer_id=i.id;
ALTER TABLE catalog.store_items ALTER COLUMN stock_id SET NOT NULL;
ALTER TABLE catalog.store_items ADD CONSTRAINT store_item_stock_basis
    FOREIGN KEY (stock_id,sku_id,unit) REFERENCES inventory.stock(id,sku_id,unit)
    DEFERRABLE INITIALLY DEFERRED;
ALTER TABLE catalog.store_items ADD CONSTRAINT store_item_stock_snapshot UNIQUE (id,stock_id);
ALTER TABLE commerce.order_items ADD COLUMN stock_id uuid;
UPDATE commerce.order_items oi SET stock_id=i.stock_id FROM catalog.store_items i WHERE i.id=oi.item_id;
ALTER TABLE commerce.order_items ALTER COLUMN stock_id SET NOT NULL;
ALTER TABLE commerce.order_items ADD CONSTRAINT order_item_stock_snapshot
    FOREIGN KEY (item_id,stock_id) REFERENCES catalog.store_items(id,stock_id);
ALTER TABLE catalog.store_items DROP CONSTRAINT store_item_stock_required;
ALTER TABLE catalog.store_items DROP CONSTRAINT store_item_private_sku;
ALTER TABLE inventory.stock DROP CONSTRAINT stock_pkey;
ALTER TABLE inventory.stock ADD PRIMARY KEY (id);
CREATE INDEX store_items_stock_id_idx ON catalog.store_items(stock_id,id);

-- Stock identity is now the common serialization point. Every path changing
-- stock or offer/product terms locks stock before any affected offer. Existing
-- owner/checkout checks and order state machines remain the public authority.
-- +goose StatementBegin
CREATE FUNCTION inventory.initialize_available(target_sku uuid, stock_unit text, quantity integer)
RETURNS uuid LANGUAGE sql SET search_path = pg_catalog AS $$
    INSERT INTO inventory.stock (sku_id,unit,available_qty) VALUES (target_sku,stock_unit,quantity)
    RETURNING id;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION inventory.set_available(target_stock uuid, quantity integer)
RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
    UPDATE inventory.stock SET available_qty=quantity WHERE id=target_stock;
    IF NOT FOUND THEN RAISE EXCEPTION 'Missing stock'; END IF;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION inventory.adjust_available(target_stock uuid, delta integer)
RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
    UPDATE inventory.stock SET available_qty=available_qty+delta WHERE id=target_stock;
    IF NOT FOUND THEN RAISE EXCEPTION 'Missing stock'; END IF;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION catalog.bump_stock_offer_revisions(target_stock uuid)
RETURNS void LANGUAGE sql SET search_path = pg_catalog AS $$
    UPDATE catalog.store_items SET revision=revision+1 WHERE stock_id=target_stock;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.initialize_available(uuid,text,integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION inventory.set_available(uuid,integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION inventory.adjust_available(uuid,integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION catalog.bump_stock_offer_revisions(uuid) FROM PUBLIC;

CREATE OR REPLACE VIEW catalog.owner_items AS
    SELECT l.provider_subject, i.id, i.store_id, p.title, i.unit, i.price_minor, i.currency, s.available_qty AS stock_qty, i.available, i.revision
    FROM catalog.store_items i
    JOIN catalog.store_skus k ON k.id = i.sku_id AND k.store_id = i.store_id
    JOIN catalog.variants v ON v.id = k.variant_id AND v.store_id = k.store_id
    JOIN catalog.products p ON p.id = v.product_id AND p.store_id = v.store_id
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
    JOIN catalog.products p ON p.id = v.product_id AND p.store_id = v.store_id
    JOIN inventory.stock s ON s.id = i.stock_id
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

    SELECT i.id INTO result
    FROM catalog.store_items i
    JOIN catalog.store_skus k ON k.id = i.sku_id AND k.store_id = i.store_id
    JOIN catalog.variants v ON v.id = k.variant_id AND v.store_id = k.store_id
    JOIN catalog.products p ON p.id = v.product_id AND p.store_id = v.store_id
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

    -- A shared stock's unit cannot be changed by a single offer editor.
    IF item_unit <> current_item.unit THEN
        IF EXISTS (SELECT FROM catalog.store_items WHERE stock_id=current_item.stock_id AND id<>target_item)
        THEN RETURN -1; END IF;
        UPDATE inventory.stock SET unit=item_unit WHERE id=current_item.stock_id;
    END IF;
    UPDATE catalog.store_items
    SET unit = item_unit,
        price_minor = item_price,
        currency = item_currency,
        available = item_available
    WHERE id = target_item;
    PERFORM catalog.rename_private_product(current_item.sku_id, target_store, item_title);
    PERFORM inventory.set_available(current_item.stock_id, item_stock);
    PERFORM catalog.bump_stock_offer_revisions(current_item.stock_id);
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

    -- Lock distinct stock identities in stable order, before locking offers.
    PERFORM s.id FROM inventory.stock s
    WHERE s.id IN (SELECT i.stock_id FROM catalog.store_items i
                   WHERE i.store_id=target_store AND i.id=ANY(item_ids))
    ORDER BY s.id FOR UPDATE OF s;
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
       computed_total < 1 OR computed_total > 9007199254740991 THEN
        RETURN -3;
    END IF;
    IF EXISTS (
        SELECT 1 FROM (
            SELECT i.stock_id, SUM(r.qty) AS demanded
            FROM unnest(item_ids,quantities) AS r(item_id,qty)
            JOIN catalog.store_items i ON i.id=r.item_id AND i.store_id=target_store
            GROUP BY i.stock_id
        ) d JOIN inventory.stock s ON s.id=d.stock_id
        WHERE d.demanded>s.available_qty
    ) THEN RETURN -3; END IF;
    final_total := computed_total::bigint;

    PERFORM inventory.adjust_available(d.stock_id, -d.quantity)
    FROM (
        SELECT i.stock_id, SUM(r.qty)::integer AS quantity
        FROM unnest(item_ids,quantities) AS r(item_id,qty)
        JOIN catalog.store_items i ON i.id=r.item_id
        GROUP BY i.stock_id
    ) d ORDER BY d.stock_id;
    PERFORM catalog.bump_stock_offer_revisions(d.stock_id)
    FROM (SELECT DISTINCT stock_id FROM catalog.store_items WHERE id=ANY(item_ids)) d
    ORDER BY d.stock_id;

    LOOP
        INSERT INTO commerce.orders (id, request_id, customer_person_id, store_id, status, currency, total_minor)
        VALUES (nextval('commerce.order_ids'), request_key, person, target_store, 'pending', order_currency, final_total)
        ON CONFLICT (id) DO NOTHING RETURNING id INTO result;
        EXIT WHEN FOUND;
    END LOOP;

    INSERT INTO commerce.order_items (order_id, item_id, stock_id, title, unit, unit_price_minor, quantity, line_total_minor)
    SELECT result, i.id, i.stock_id, p.title, i.unit, i.price_minor, r.qty, (i.price_minor::numeric * r.qty::numeric)::bigint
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

-- +goose StatementBegin
CREATE FUNCTION commerce.restore_order_stock(target_order bigint)
RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
    PERFORM s.id FROM inventory.stock s
    WHERE s.id IN (SELECT oi.stock_id FROM commerce.order_items oi WHERE oi.order_id=target_order)
    ORDER BY s.id FOR UPDATE OF s;
    PERFORM inventory.adjust_available(d.stock_id,d.quantity)
    FROM (SELECT stock_id,SUM(quantity)::integer AS quantity FROM commerce.order_items
          WHERE order_id=target_order GROUP BY stock_id) d ORDER BY d.stock_id;
    PERFORM catalog.bump_stock_offer_revisions(d.stock_id)
    FROM (SELECT DISTINCT stock_id FROM commerce.order_items WHERE order_id=target_order) d
    ORDER BY d.stock_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.restore_order_stock(bigint) FROM PUBLIC;


-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.apply_store_transition(subject uuid, target_store bigint, target_order bigint, expected bigint, action text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    required_status text;
    next_status text;
    current_order commerce.orders%ROWTYPE;
BEGIN
    CASE action
        WHEN 'accept' THEN
            required_status := 'pending';
            next_status := 'accepted';
        WHEN 'reject' THEN
            required_status := 'pending';
            next_status := 'rejected';
        WHEN 'mark_ready' THEN
            required_status := 'accepted';
            next_status := 'ready';
        WHEN 'complete' THEN
            required_status := 'ready';
            next_status := 'completed';
        ELSE
            RETURN -1;
    END CASE;

    SELECT o.* INTO current_order
    FROM commerce.orders o
    JOIN merchants.store_owners so ON so.store_id = o.store_id
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id AND l.provider_subject = subject
    JOIN identity.store_access_grants g ON g.store_id = o.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
    WHERE o.store_id = target_store AND o.id = target_order
    FOR UPDATE OF o;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF current_order.revision <> expected THEN
        IF current_order.revision - 1 = expected AND current_order.status = next_status THEN
            RETURN current_order.revision;
        END IF;
        RETURN -1;
    END IF;

    IF current_order.status <> required_status THEN
        RETURN -1;
    END IF;

    IF action = 'reject' THEN
        PERFORM commerce.restore_order_stock(target_order);
    END IF;

    UPDATE commerce.orders
    SET status = next_status, revision = revision + 1
    WHERE id = target_order;

    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.cancel_and_restock(subject uuid, target_order bigint, expected bigint)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    current_order commerce.orders%ROWTYPE;
BEGIN
    SELECT o.* INTO current_order
    FROM commerce.orders o
    JOIN identity.identity_links l ON l.person_id = o.customer_person_id AND l.provider_subject = subject
    WHERE o.id = target_order
    FOR UPDATE OF o;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF current_order.revision <> expected THEN
        IF current_order.revision - 1 = expected AND current_order.status = 'cancelled' THEN
            RETURN current_order.revision;
        END IF;
        RETURN -1;
    END IF;

    IF current_order.status <> 'pending' THEN
        RETURN -1;
    END IF;

    PERFORM commerce.restore_order_stock(target_order);

    UPDATE commerce.orders
    SET status = 'cancelled', revision = revision + 1
    WHERE id = target_order;

    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd
DROP FUNCTION inventory.initialize_available(bigint,integer);
DROP FUNCTION inventory.set_available(bigint,integer);
DROP FUNCTION inventory.adjust_available(bigint,integer);
DROP FUNCTION catalog.bump_offer_revision(bigint);
ALTER TABLE inventory.stock DROP COLUMN offer_id;
