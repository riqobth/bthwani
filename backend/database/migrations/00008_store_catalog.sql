-- +goose Up
CREATE SCHEMA catalog;
CREATE SEQUENCE catalog.item_ids MINVALUE 1 MAXVALUE 9007199254740991;

CREATE TABLE catalog.store_items (
    id bigint PRIMARY KEY CHECK (id BETWEEN 1 AND 9007199254740991),
    store_id bigint NOT NULL REFERENCES merchants.store_owners(store_id),
    request_id uuid NOT NULL UNIQUE,
    title text NOT NULL CHECK (char_length(title) BETWEEN 1 AND 120),
    unit text NOT NULL CHECK (char_length(unit) BETWEEN 1 AND 40),
    price_minor bigint NOT NULL CHECK (price_minor BETWEEN 1 AND 9007199254740991),
    currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
    stock_qty integer NOT NULL CHECK (stock_qty >= 0),
    available boolean NOT NULL DEFAULT true,
    revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0)
);
CREATE INDEX store_items_store_id_idx ON catalog.store_items(store_id, id);

GRANT USAGE ON SCHEMA catalog TO scope_runtime;

CREATE VIEW catalog.owner_items AS
    SELECT l.provider_subject, i.id, i.store_id, i.title, i.unit, i.price_minor, i.currency, i.stock_qty, i.available, i.revision
    FROM catalog.store_items i
    JOIN merchants.store_owners o ON o.store_id = i.store_id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    JOIN scope_probe.identity_links l ON l.person_id = m.person_id
    JOIN scope_probe.grants g ON g.store_id = i.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL;
GRANT SELECT ON catalog.owner_items TO scope_runtime;

CREATE VIEW catalog.public_store_items AS
    SELECT i.id, i.store_id, i.title, i.unit, i.price_minor, i.currency, i.stock_qty
    FROM catalog.store_items i
    JOIN merchants.store_drafts d ON d.store_id = i.store_id AND d.stage = 'published'
    JOIN merchants.store_owners o ON o.store_id = i.store_id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    WHERE i.available = true AND i.stock_qty > 0;
GRANT SELECT ON catalog.public_store_items TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.create_item(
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
    JOIN scope_probe.identity_links l ON l.person_id = m.person_id
    JOIN scope_probe.grants g ON g.store_id = o.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
    WHERE l.provider_subject = subject AND o.store_id = target_store
    FOR UPDATE OF m FOR SHARE OF o, l, g;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT i.id INTO result
    FROM catalog.store_items i
    WHERE i.request_id = request_key
      AND i.store_id = target_store
      AND (i.title, i.unit, i.price_minor, i.currency, i.stock_qty, i.available)
          = (item_title, item_unit, item_price, item_currency, item_stock, item_available);
    IF FOUND THEN RETURN result; END IF;

    IF EXISTS (SELECT 1 FROM catalog.store_items WHERE request_id = request_key) THEN
        RETURN -1;
    END IF;

    LOOP
        INSERT INTO catalog.store_items (id, store_id, request_id, title, unit, price_minor, currency, stock_qty, available)
        VALUES (nextval('catalog.item_ids'), target_store, request_key, item_title, item_unit, item_price, item_currency, item_stock, item_available)
        ON CONFLICT (id) DO NOTHING RETURNING id INTO result;
        EXIT WHEN FOUND;
    END LOOP;
    RETURN result;
EXCEPTION WHEN unique_violation THEN
    RETURN -1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.create_item(uuid,bigint,uuid,text,text,bigint,text,integer,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.create_item(uuid,bigint,uuid,text,text,bigint,text,integer,boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.update_item(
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
BEGIN
    SELECT i.* INTO current_item
    FROM catalog.store_items i
    JOIN merchants.store_owners o ON o.store_id = i.store_id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    JOIN scope_probe.identity_links l ON l.person_id = m.person_id
    JOIN scope_probe.grants g ON g.store_id = i.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
    WHERE l.provider_subject = subject AND i.store_id = target_store AND i.id = target_item
    FOR UPDATE OF i;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF current_item.revision <> expected THEN
        IF current_item.revision - 1 = expected AND
           (current_item.title, current_item.unit, current_item.price_minor, current_item.currency, current_item.stock_qty, current_item.available)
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
        stock_qty = item_stock,
        available = item_available,
        revision = revision + 1
    WHERE id = target_item;
    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.update_item(uuid,bigint,bigint,bigint,text,text,bigint,text,integer,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.update_item(uuid,bigint,bigint,bigint,text,text,bigint,text,integer,boolean) TO scope_runtime;
