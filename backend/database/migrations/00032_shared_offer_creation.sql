-- +goose Up
-- Preserve the original command acknowledgement independently of mutable offer
-- terms and stock balances. The catalogue owns the intent; no inventory write.
CREATE TABLE catalog.shared_offer_intents (
    offer_id bigint PRIMARY KEY REFERENCES catalog.store_items(id),
    source_item_id bigint NOT NULL REFERENCES catalog.store_items(id),
    source_revision bigint NOT NULL CHECK (source_revision>0),
    price_minor bigint NOT NULL CHECK (price_minor BETWEEN 1 AND 9007199254740991),
    currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
    available boolean NOT NULL,
    CHECK (source_item_id<>offer_id)
);
-- +goose StatementBegin
CREATE FUNCTION catalog.create_shared_offer(subject uuid,target_store bigint,target_item bigint,
    request_key uuid,expected bigint,item_price bigint,item_currency text,item_available boolean)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    merchant bigint;
    source_item catalog.store_items%ROWTYPE;
    prior RECORD;
    result bigint;
BEGIN
    IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
       OR expected IS NULL OR expected<1 OR item_price IS NULL OR item_price NOT BETWEEN 1 AND 9007199254740991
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
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.create_shared_offer(uuid,bigint,bigint,uuid,bigint,bigint,text,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.create_shared_offer(uuid,bigint,bigint,uuid,bigint,bigint,text,boolean) TO scope_runtime;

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
