-- +goose Up
-- First Inventory increment: move the existing discrete available quantity,
-- not inferred physical/on-hand or historical movement data. One stock row
-- per existing offer; shared stock identities, locations and movements follow.
-- Preserve offer IDs, existing order snapshots, revisions and HTTP contracts.
CREATE SCHEMA inventory;
CREATE TABLE inventory.stock (
    offer_id bigint PRIMARY KEY REFERENCES catalog.store_items(id),
    available_qty integer NOT NULL CHECK (available_qty >= 0)
);
INSERT INTO inventory.stock (offer_id, available_qty)
SELECT id, stock_qty FROM catalog.store_items;
-- Every offer has exactly one authoritative stock row at transaction commit.
ALTER TABLE catalog.store_items ADD CONSTRAINT store_item_stock_required
    FOREIGN KEY (id) REFERENCES inventory.stock(offer_id)
    DEFERRABLE INITIALLY DEFERRED;

-- The caller holds the existing offer lock. These private owner operations
-- are invoked inside the existing Catalog/Commerce transactions, not by API clients.
-- +goose StatementBegin
CREATE FUNCTION inventory.initialize_available(target_offer bigint, quantity integer)
RETURNS void LANGUAGE sql SET search_path = pg_catalog AS $$
    INSERT INTO inventory.stock (offer_id, available_qty) VALUES (target_offer, quantity);
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION inventory.set_available(target_offer bigint, quantity integer)
RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
    UPDATE inventory.stock SET available_qty = quantity WHERE offer_id = target_offer;
    IF NOT FOUND THEN RAISE EXCEPTION 'Missing offer stock'; END IF;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION inventory.adjust_available(target_offer bigint, delta integer)
RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
    UPDATE inventory.stock SET available_qty = available_qty + delta WHERE offer_id = target_offer;
    IF NOT FOUND THEN RAISE EXCEPTION 'Missing offer stock'; END IF;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.initialize_available(bigint,integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION inventory.set_available(bigint,integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION inventory.adjust_available(bigint,integer) FROM PUBLIC;

-- Preserve the catalog's existing optimistic concurrency token on reservations
-- and returns; stock operations do not write catalogue rows themselves.
-- +goose StatementBegin
CREATE FUNCTION catalog.bump_offer_revision(target_offer bigint)
RETURNS void LANGUAGE sql SET search_path = pg_catalog AS $$
    UPDATE catalog.store_items SET revision = revision + 1 WHERE id = target_offer;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.bump_offer_revision(bigint) FROM PUBLIC;

CREATE OR REPLACE VIEW catalog.owner_items AS
    SELECT l.provider_subject, i.id, i.store_id, i.title, i.unit, i.price_minor, i.currency, s.available_qty AS stock_qty, i.available, i.revision
    FROM catalog.store_items i
    JOIN inventory.stock s ON s.offer_id = i.id
    JOIN merchants.store_owners o ON o.store_id = i.store_id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id
    JOIN identity.store_access_grants g ON g.store_id = i.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL;

CREATE OR REPLACE VIEW catalog.public_store_items AS
    SELECT i.id, i.store_id, i.title, i.unit, i.price_minor, i.currency, s.available_qty AS stock_qty
    FROM catalog.store_items i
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
    JOIN inventory.stock s ON s.offer_id = i.id
    WHERE i.request_id = request_key
      AND i.store_id = target_store
      AND (i.title, i.unit, i.price_minor, i.currency, s.available_qty, i.available)
          = (item_title, item_unit, item_price, item_currency, item_stock, item_available);
    IF FOUND THEN RETURN result; END IF;

    IF EXISTS (SELECT 1 FROM catalog.store_items WHERE request_id = request_key) THEN
        RETURN -1;
    END IF;

    LOOP
        INSERT INTO catalog.store_items (id, store_id, request_id, title, unit, price_minor, currency, available)
        VALUES (nextval('catalog.item_ids'), target_store, request_key, item_title, item_unit, item_price, item_currency, item_available)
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
    IF current_item.revision <> expected THEN
        IF current_item.revision - 1 = expected AND
           (current_item.title, current_item.unit, current_item.price_minor, current_item.currency, current_stock, current_item.available)
            = (item_title, item_unit, item_price, item_currency, item_stock, item_available)
        THEN
            RETURN current_item.revision;
        END IF;
        RETURN -1;
    END IF;

    UPDATE catalog.store_items
    SET title = item_title,
        unit = item_unit,
        price_minor = item_price,
        currency = item_currency,
        available = item_available,
        revision = revision + 1
    WHERE id = target_item;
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
    SELECT result, i.id, i.title, i.unit, i.price_minor, r.qty, (i.price_minor::numeric * r.qty::numeric)::bigint
    FROM unnest(item_ids, quantities) AS r(item_id, qty)
    JOIN catalog.store_items i ON i.id = r.item_id AND i.store_id = target_store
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
        PERFORM i.id
        FROM catalog.store_items i
        JOIN commerce.order_items oi ON oi.item_id = i.id
        WHERE oi.order_id = target_order
        ORDER BY i.id
        FOR UPDATE OF i;

        PERFORM inventory.adjust_available(oi.item_id, oi.quantity)
        FROM commerce.order_items oi
        WHERE oi.order_id = target_order ORDER BY oi.item_id;
        PERFORM catalog.bump_offer_revision(oi.item_id)
        FROM commerce.order_items oi
        WHERE oi.order_id = target_order ORDER BY oi.item_id;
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

    PERFORM i.id
    FROM catalog.store_items i
    JOIN commerce.order_items oi ON oi.item_id = i.id
    WHERE oi.order_id = target_order
    ORDER BY i.id
    FOR UPDATE OF i;

    PERFORM inventory.adjust_available(oi.item_id, oi.quantity)
    FROM commerce.order_items oi
    WHERE oi.order_id = target_order ORDER BY oi.item_id;
    PERFORM catalog.bump_offer_revision(oi.item_id)
    FROM commerce.order_items oi
    WHERE oi.order_id = target_order ORDER BY oi.item_id;

    UPDATE commerce.orders
    SET status = 'cancelled', revision = revision + 1
    WHERE id = target_order;

    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd

DROP TRIGGER advance_stock_revision ON catalog.store_items;
DROP FUNCTION catalog.advance_stock_revision();
ALTER TABLE catalog.store_items DROP COLUMN stock_qty;
