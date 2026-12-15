-- +goose Up
-- Capture only new private creation input. Never backfill a mutable offer
-- projection as its original creation event.
CREATE TABLE catalog.private_offer_intents (
    offer_id bigint PRIMARY KEY REFERENCES catalog.store_items(id),
    title text NOT NULL CHECK (char_length(title) BETWEEN 1 AND 120),
    unit text NOT NULL CHECK (char_length(unit) BETWEEN 1 AND 40),
    price_minor bigint NOT NULL CHECK (price_minor BETWEEN 1 AND 9007199254740991),
    currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
    stock_qty integer NOT NULL CHECK (stock_qty>=0),
    available boolean NOT NULL
);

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
CREATE FUNCTION catalog.owner_private_creation(subject uuid,target_store bigint,request_key uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT jsonb_build_object('storeId',i.store_id,'itemId',i.id,'requestId',i.request_id,
        'title',e.title,'unit',e.unit,'priceMinor',e.price_minor,'currency',e.currency,
        'stockQty',e.stock_qty,'available',e.available)
    FROM catalog.store_items i
    JOIN catalog.private_offer_intents e ON e.offer_id=i.id
    JOIN catalog.owner_items o ON o.id=i.id AND o.store_id=i.store_id
    WHERE o.provider_subject=subject AND i.store_id=target_store AND i.request_id=request_key
    LIMIT 1;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.owner_private_creation(uuid,bigint,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.owner_private_creation(uuid,bigint,uuid) TO scope_runtime;
