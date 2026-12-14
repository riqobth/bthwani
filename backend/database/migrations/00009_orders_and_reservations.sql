-- +goose Up
CREATE SCHEMA commerce;
CREATE SEQUENCE commerce.order_ids MINVALUE 1 MAXVALUE 9007199254740991;

CREATE TABLE commerce.orders (
    id bigint PRIMARY KEY CHECK (id BETWEEN 1 AND 9007199254740991),
    request_id uuid NOT NULL UNIQUE,
    customer_person_id bigint NOT NULL REFERENCES scope_probe.people(id),
    store_id bigint NOT NULL REFERENCES merchants.store_owners(store_id),
    status text NOT NULL CHECK (status IN ('pending', 'accepted', 'ready', 'completed', 'cancelled', 'rejected')),
    currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
    total_minor bigint NOT NULL CHECK (total_minor BETWEEN 1 AND 9007199254740991),
    revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0),
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE commerce.order_items (
    order_id bigint NOT NULL REFERENCES commerce.orders(id),
    item_id bigint NOT NULL REFERENCES catalog.store_items(id),
    title text NOT NULL CHECK (char_length(title) BETWEEN 1 AND 120),
    unit text NOT NULL CHECK (char_length(unit) BETWEEN 1 AND 40),
    unit_price_minor bigint NOT NULL CHECK (unit_price_minor BETWEEN 1 AND 9007199254740991),
    quantity integer NOT NULL CHECK (quantity > 0),
    line_total_minor bigint NOT NULL CHECK (line_total_minor BETWEEN 1 AND 9007199254740991),
    PRIMARY KEY (order_id, item_id)
);

CREATE INDEX orders_customer_idx ON commerce.orders(customer_person_id, id);
CREATE INDEX orders_store_idx ON commerce.orders(store_id, id);

GRANT USAGE ON SCHEMA commerce TO scope_runtime;

CREATE VIEW commerce.customer_orders AS
    SELECT l.provider_subject, o.id, o.store_id, o.status, o.currency, o.total_minor, o.revision
    FROM commerce.orders o
    JOIN scope_probe.identity_links l ON l.person_id = o.customer_person_id;
GRANT SELECT ON commerce.customer_orders TO scope_runtime;

CREATE VIEW commerce.customer_order_items AS
    SELECT l.provider_subject, oi.order_id, oi.item_id, oi.title, oi.unit, oi.unit_price_minor, oi.quantity, oi.line_total_minor
    FROM commerce.order_items oi
    JOIN commerce.orders o ON o.id = oi.order_id
    JOIN scope_probe.identity_links l ON l.person_id = o.customer_person_id;
GRANT SELECT ON commerce.customer_order_items TO scope_runtime;

CREATE VIEW commerce.store_orders AS
    SELECT l.provider_subject, o.id, o.store_id, o.status, o.currency, o.total_minor, o.revision
    FROM commerce.orders o
    JOIN merchants.store_owners so ON so.store_id = o.store_id
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
    JOIN scope_probe.identity_links l ON l.person_id = m.person_id
    JOIN scope_probe.grants g ON g.store_id = o.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL;
GRANT SELECT ON commerce.store_orders TO scope_runtime;

CREATE VIEW commerce.store_order_items AS
    SELECT l.provider_subject, oi.order_id, o.store_id, oi.item_id, oi.title, oi.unit, oi.unit_price_minor, oi.quantity, oi.line_total_minor
    FROM commerce.order_items oi
    JOIN commerce.orders o ON o.id = oi.order_id
    JOIN merchants.store_owners so ON so.store_id = o.store_id
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
    JOIN scope_probe.identity_links l ON l.person_id = m.person_id
    JOIN scope_probe.grants g ON g.store_id = o.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL;
GRANT SELECT ON commerce.store_order_items TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.create_order(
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
    FROM scope_probe.identity_links l
    JOIN scope_probe.people p ON p.id = l.person_id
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
    WHERE i.available = true AND i.stock_qty >= r.qty;

    IF matched_count <> cardinality(item_ids) OR currency_count <> 1 OR
       computed_total < 1 OR computed_total > 9007199254740991 THEN
        RETURN -3;
    END IF;
    final_total := computed_total::bigint;

    UPDATE catalog.store_items i
    SET stock_qty = i.stock_qty - r.qty
    FROM unnest(item_ids, quantities) AS r(item_id, qty)
    WHERE i.id = r.item_id AND i.store_id = target_store;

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

    RETURN result;
EXCEPTION WHEN unique_violation THEN
    RETURN -1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_order(uuid,bigint,uuid,bigint[],integer[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION commerce.create_order(uuid,bigint,uuid,bigint[],integer[]) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.cancel_customer_order(subject uuid, target_order bigint, expected bigint)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    current_order commerce.orders%ROWTYPE;
BEGIN
    SELECT o.* INTO current_order
    FROM commerce.orders o
    JOIN scope_probe.identity_links l ON l.person_id = o.customer_person_id AND l.provider_subject = subject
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

    UPDATE catalog.store_items i
    SET stock_qty = i.stock_qty + oi.quantity
    FROM commerce.order_items oi
    WHERE oi.order_id = target_order AND i.id = oi.item_id;

    UPDATE commerce.orders
    SET status = 'cancelled', revision = revision + 1
    WHERE id = target_order;

    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.cancel_customer_order(uuid,bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION commerce.cancel_customer_order(uuid,bigint,bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.transition_store_order(subject uuid, target_store bigint, target_order bigint, expected bigint, action text)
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
    JOIN scope_probe.identity_links l ON l.person_id = m.person_id AND l.provider_subject = subject
    JOIN scope_probe.grants g ON g.store_id = o.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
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

        UPDATE catalog.store_items i
        SET stock_qty = i.stock_qty + oi.quantity
        FROM commerce.order_items oi
        WHERE oi.order_id = target_order AND i.id = oi.item_id;
    END IF;

    UPDATE commerce.orders
    SET status = next_status, revision = revision + 1
    WHERE id = target_order;

    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.transition_store_order(uuid,bigint,bigint,bigint,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION commerce.transition_store_order(uuid,bigint,bigint,bigint,text) TO scope_runtime;
