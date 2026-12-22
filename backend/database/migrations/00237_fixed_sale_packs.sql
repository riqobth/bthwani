-- +goose Up
-- Only newly created stock receives a measured identity. Existing units remain opaque.
CREATE TABLE inventory.fixed_sale_packs (
 stock_id uuid PRIMARY KEY REFERENCES inventory.stock(id),
 kind text NOT NULL CHECK (kind IN ('mass','volume','length')),
 base_amount bigint NOT NULL CHECK (base_amount BETWEEN 1 AND 9007199254740991)
);
-- +goose StatementBegin
CREATE FUNCTION inventory.guard_fixed_pack_unit() RETURNS trigger
LANGUAGE plpgsql SET search_path=pg_catalog AS $$
BEGIN
 IF NEW.unit IS DISTINCT FROM OLD.unit AND EXISTS
  (SELECT FROM inventory.fixed_sale_packs WHERE stock_id=OLD.id)
 THEN RAISE EXCEPTION 'Fixed sale pack unit cannot change' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
CREATE TRIGGER fixed_pack_unit_guard BEFORE UPDATE OF unit ON inventory.stock
 FOR EACH ROW EXECUTE FUNCTION inventory.guard_fixed_pack_unit();
-- +goose StatementBegin
CREATE FUNCTION catalog.create_measured_shared_offer(subject uuid,target_store bigint,variant bigint,
 request_key uuid,unit text,price bigint,currency text,quantity integer,available boolean,
 kind text,base_amount bigint,available_base bigint,rate_minor bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
 OR (rate_minor::numeric*base_amount)%1000<>0 OR (rate_minor::numeric*base_amount)/1000>9007199254740991
 OR quantity IS DISTINCT FROM (available_base/base_amount)::bigint
 OR price IS DISTINCT FROM ((rate_minor::numeric*base_amount)/1000)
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
REVOKE ALL ON FUNCTION inventory.guard_fixed_pack_unit() FROM PUBLIC;
REVOKE ALL ON FUNCTION catalog.create_measured_shared_offer(uuid,bigint,bigint,uuid,text,bigint,text,integer,boolean,text,bigint,bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.create_measured_shared_offer(uuid,bigint,bigint,uuid,text,bigint,text,integer,boolean,text,bigint,bigint,bigint) TO scope_runtime;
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
-- +goose Down
-- Preserve fixed pack identity and recorded stock through forward recovery.
