-- +goose Up
-- Draft only. Measured stock is explicitly typed at creation.
-- +goose StatementBegin
CREATE FUNCTION inventory.measured_base_unit(kind text) RETURNS text
LANGUAGE sql IMMUTABLE STRICT SET search_path=pg_catalog AS $$
 SELECT CASE kind WHEN 'mass' THEN 'غ' WHEN 'volume' THEN 'مل' WHEN 'length' THEN 'مم' END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.measured_base_unit(text) FROM PUBLIC,scope_runtime;
CREATE TABLE inventory.variable_sale_units (
 stock_id uuid PRIMARY KEY REFERENCES inventory.stock(id),
 kind text NOT NULL CHECK(kind IN ('mass','volume','length')),
 basis_base integer NOT NULL DEFAULT 1000 CHECK(basis_base=1000)
);
REVOKE ALL ON inventory.variable_sale_units FROM PUBLIC,scope_runtime;

-- Reviewed commercial terms change independently of physical stock movement.
CREATE TABLE catalog.variable_offer_terms (
 item_id bigint PRIMARY KEY REFERENCES catalog.store_items(id),
 revision bigint NOT NULL DEFAULT 1 CHECK(revision>0)
);
REVOKE ALL ON catalog.variable_offer_terms FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION catalog.advance_variable_offer_terms() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF (NEW.price_minor,NEW.currency,NEW.available,NEW.unit) IS DISTINCT FROM
    (OLD.price_minor,OLD.currency,OLD.available,OLD.unit) THEN
  UPDATE catalog.variable_offer_terms SET revision=revision+1 WHERE item_id=NEW.id;
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
CREATE TRIGGER advance_variable_offer_terms AFTER UPDATE OF price_minor,currency,available,unit
 ON catalog.store_items FOR EACH ROW EXECUTE FUNCTION catalog.advance_variable_offer_terms();
REVOKE ALL ON FUNCTION catalog.advance_variable_offer_terms() FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.validate_variable_sale_unit() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF NOT EXISTS (SELECT FROM inventory.stock s WHERE s.id=NEW.stock_id
   AND s.parent_stock_id IS NULL AND s.unit=inventory.measured_base_unit(NEW.kind))
   OR EXISTS (SELECT FROM inventory.fixed_sale_packs WHERE stock_id=NEW.stock_id)
 THEN RAISE EXCEPTION 'Invalid variable stock identity' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
CREATE TRIGGER validate_variable_sale_unit BEFORE INSERT ON inventory.variable_sale_units
 FOR EACH ROW EXECUTE FUNCTION inventory.validate_variable_sale_unit();
-- +goose StatementBegin
CREATE FUNCTION commerce.preserve_measured_evidence() RETURNS trigger
LANGUAGE plpgsql SET search_path=pg_catalog AS $$
BEGIN RAISE EXCEPTION 'Measured evidence is immutable' USING ERRCODE='23514'; END;
$$;
-- +goose StatementEnd
CREATE TRIGGER immutable_variable_sale_unit BEFORE UPDATE OR DELETE ON inventory.variable_sale_units
 FOR EACH ROW EXECUTE FUNCTION commerce.preserve_measured_evidence();
-- +goose StatementBegin
CREATE FUNCTION inventory.guard_variable_sale_unit() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF NEW.unit IS DISTINCT FROM OLD.unit AND EXISTS (
   SELECT FROM inventory.variable_sale_units WHERE stock_id=coalesce(OLD.parent_stock_id,OLD.id))
 THEN RAISE EXCEPTION 'Variable stock unit cannot change' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
CREATE TRIGGER guard_variable_sale_unit BEFORE UPDATE OF unit ON inventory.stock
 FOR EACH ROW EXECUTE FUNCTION inventory.guard_variable_sale_unit();
REVOKE ALL ON FUNCTION inventory.validate_variable_sale_unit(),inventory.guard_variable_sale_unit(),
 commerce.preserve_measured_evidence() FROM PUBLIC,scope_runtime;

CREATE TABLE commerce.order_measured_quantities (
 order_id bigint NOT NULL, item_id bigint NOT NULL,
 kind text NOT NULL CHECK(kind IN ('mass','volume','length')),
 requested_base integer NOT NULL CHECK(requested_base>0),
 basis_base integer NOT NULL CHECK(basis_base=1000),
 rate_minor bigint NOT NULL CHECK(rate_minor BETWEEN 0 AND 9007199254740991),
 currency text NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
 offer_revision bigint NOT NULL CHECK(offer_revision>0),
 amount_minor bigint NOT NULL CHECK(amount_minor BETWEEN 0 AND 9007199254740991),
 PRIMARY KEY(order_id,item_id),
 FOREIGN KEY(order_id,item_id) REFERENCES commerce.order_items(order_id,item_id),
 CHECK(catalog.measured_price_minor(rate_minor,requested_base) IS NOT NULL
       AND amount_minor=catalog.measured_price_minor(rate_minor,requested_base))
);
CREATE TRIGGER immutable_order_measured_quantity BEFORE UPDATE OR DELETE ON commerce.order_measured_quantities
 FOR EACH ROW EXECUTE FUNCTION commerce.preserve_measured_evidence();
REVOKE ALL ON commerce.order_measured_quantities FROM PUBLIC,scope_runtime;

-- The old owner view remains available only to scoped internal operations.
-- Legacy clients must never interpret a rate as a per-item price.
ALTER VIEW catalog.owner_items RENAME TO owner_items_all;
REVOKE ALL ON catalog.owner_items_all FROM PUBLIC,scope_runtime;
CREATE VIEW catalog.owner_items AS
 SELECT o.* FROM catalog.owner_items_all o JOIN catalog.store_items i ON i.id=o.id
 WHERE NOT EXISTS (SELECT FROM inventory.variable_sale_units v WHERE v.stock_id=i.stock_id);
GRANT SELECT ON catalog.owner_items TO scope_runtime;
ALTER VIEW catalog.public_store_items RENAME TO public_store_items_all;
REVOKE ALL ON catalog.public_store_items_all FROM PUBLIC,scope_runtime;
CREATE VIEW catalog.public_store_items AS
 SELECT o.* FROM catalog.public_store_items_all o JOIN catalog.store_items i ON i.id=o.id
 WHERE NOT EXISTS (SELECT FROM inventory.variable_sale_units v WHERE v.stock_id=i.stock_id);
GRANT SELECT ON catalog.public_store_items TO scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION commerce.create_order_on_stock_typed(
    subject uuid,
    target_store bigint,
    request_key uuid,
    item_ids bigint[],
    quantities integer[],
    req_handover_method text,
    req_service_area_id bigint,
    req_delivery_address text,
    req_recipient_name text,
    req_stock_branch uuid,
    req_kind text, expected_revision bigint, expected_rate bigint, expected_currency text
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

    IF req_kind IS NOT NULL AND (
       req_kind NOT IN ('mass','volume','length') OR cardinality(item_ids)<>1
       OR array_ndims(item_ids)<>1 OR array_lower(item_ids,1)<>1
       OR array_ndims(quantities)<>1 OR array_lower(quantities,1)<>1
       OR expected_revision IS NULL OR expected_revision<1
       OR expected_rate IS NULL OR expected_rate NOT BETWEEN 0 AND 9007199254740991
       OR expected_currency IS NULL OR expected_currency !~ '^[A-Z]{3}$'
       OR req_handover_method IS DISTINCT FROM 'pickup'
    ) THEN RETURN -2; END IF;

    IF EXISTS (
        SELECT 1 FROM unnest(item_ids, quantities) AS r(item_id, qty)
        WHERE r.item_id IS NULL OR r.item_id < 1 OR r.item_id > 9007199254740991 OR
              r.qty IS NULL OR r.qty < 1 OR r.qty > CASE WHEN req_kind IS NULL THEN 10000 ELSE 2147483647 END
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

    -- A saved measured review cannot be spent by a legacy count-based
    -- command, even when called directly without the HTTP checkout guard.
    IF req_kind IS NULL AND EXISTS(
      SELECT FROM commerce.checkout_attempts a WHERE a.request_id=request_key AND
        (a.customer_person_id<>person
         OR (a.closed AND NOT EXISTS(SELECT FROM commerce.orders o WHERE o.request_id=request_key))
         OR EXISTS(SELECT FROM jsonb_array_elements(CASE WHEN jsonb_typeof(a.reviewed_body->'items')='array'
           THEN a.reviewed_body->'items' ELSE '[]'::jsonb END) line WHERE line ? 'measuredQuantity'))
    ) THEN RETURN -1; END IF;

    SELECT o.id, o.customer_person_id, o.store_id, o.handover_method,
           o.delivery_service_area_id, o.delivery_address, o.recipient_name
    INTO existing_order
    FROM commerce.orders o
    WHERE o.request_id = request_key
    FOR SHARE;
    IF FOUND THEN
        -- A legacy request cannot replay a measured priced lot as one unit.
        IF req_kind IS NULL AND EXISTS (
          SELECT FROM commerce.order_measured_quantities WHERE order_id=existing_order.id
        ) THEN RETURN -1; END IF;
        IF req_kind IS NOT NULL THEN
          IF existing_order.customer_person_id=person AND existing_order.store_id=target_store
             AND existing_order.handover_method IS NOT DISTINCT FROM req_handover_method
             AND existing_order.delivery_service_area_id IS NOT DISTINCT FROM req_service_area_id
             AND existing_order.delivery_address IS NOT DISTINCT FROM req_delivery_address
             AND existing_order.recipient_name IS NOT DISTINCT FROM req_recipient_name
             AND EXISTS (SELECT FROM commerce.order_measured_quantities m
               WHERE m.order_id=existing_order.id AND m.item_id=item_ids[1]
               AND m.kind=req_kind AND m.requested_base=quantities[1]
               AND m.offer_revision=expected_revision AND m.rate_minor=expected_rate
               AND m.currency=expected_currency)
          THEN RETURN existing_order.id; END IF;
          RETURN -1;
        END IF;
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

    -- Legacy requests may never interpret measured base units as item counts.
    IF req_kind IS NULL AND EXISTS (
      SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units m ON m.stock_id=i.stock_id
      WHERE i.store_id=target_store AND i.id=ANY(item_ids)
    ) THEN RETURN -3; END IF;
    IF req_kind IS NOT NULL AND NOT EXISTS (
      SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units m ON m.stock_id=i.stock_id
      WHERE i.store_id=target_store AND i.id=item_ids[1] AND m.kind=req_kind
        AND m.basis_base=1000 AND EXISTS (SELECT FROM catalog.variable_offer_terms t WHERE t.item_id=i.id AND t.revision=expected_revision)
        AND i.price_minor=expected_rate AND i.currency=expected_currency
        AND i.unit=inventory.measured_base_unit(req_kind)
        AND catalog.measured_price_minor(i.price_minor,quantities[1]) IS NOT NULL
    ) THEN RETURN -1; END IF;

    SELECT count(*)::integer,
           count(DISTINCT i.currency)::integer,
           MIN(i.currency),
           CASE WHEN req_kind IS NULL THEN COALESCE(SUM(i.price_minor::numeric * r.qty::numeric), 0)
                ELSE catalog.measured_price_minor(min(i.price_minor),min(r.qty)::bigint)::numeric END
    INTO matched_count, currency_count, order_currency, computed_total
    FROM unnest(item_ids, quantities) AS r(item_id, qty)
    JOIN catalog.store_items i ON i.id = r.item_id AND i.store_id = target_store
    WHERE i.available = true;

    IF matched_count <> cardinality(item_ids) OR currency_count <> 1 OR
       computed_total IS NULL OR computed_total < 0 OR computed_total > 9007199254740991 THEN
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
        WHERE s.id IS NULL OR d.demanded>CASE WHEN req_kind IS NULL THEN s.available_qty
          ELSE inventory.saleable_lot_qty(s.id,s.available_qty) END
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
    SELECT result, i.id, i.stock_id, CASE WHEN req_stock_branch IS NULL THEN i.stock_id ELSE located.id END, p.title,
           CASE WHEN req_kind IS NULL THEN i.unit ELSE r.qty::text||' '||inventory.measured_base_unit(req_kind) END,
           CASE WHEN req_kind IS NULL THEN i.price_minor ELSE final_total END,
           CASE WHEN req_kind IS NULL THEN r.qty ELSE 1 END,
           CASE WHEN req_kind IS NULL THEN (i.price_minor::numeric * r.qty::numeric)::bigint ELSE final_total END
    FROM unnest(item_ids, quantities) AS r(item_id, qty)
    JOIN catalog.store_items i ON i.id = r.item_id AND i.store_id = target_store
    LEFT JOIN inventory.stock located ON located.parent_stock_id=i.stock_id
        AND located.branch_store_id=target_store AND located.branch_id=req_stock_branch
    JOIN catalog.store_skus k ON k.id = i.sku_id AND k.store_id = i.store_id
    JOIN catalog.variants v ON v.id = k.variant_id AND v.store_id = k.store_id
    JOIN catalog.effective_products p ON p.id = v.product_id AND p.store_id = v.store_id
    ORDER BY i.id;

    IF req_kind IS NOT NULL THEN
      INSERT INTO commerce.order_measured_quantities
        (order_id,item_id,kind,requested_base,basis_base,rate_minor,currency,offer_revision,amount_minor)
      VALUES(result,item_ids[1],req_kind,quantities[1],1000,expected_rate,expected_currency,expected_revision,final_total);
    END IF;

    PERFORM inventory.reserve(result,d.stock_id,d.unit,d.quantity)
    FROM (SELECT oi.stock_id,s.unit,
            sum(CASE WHEN req_kind IS NULL THEN oi.quantity ELSE quantities[1] END)::integer AS quantity
          FROM commerce.order_items oi JOIN inventory.stock s ON s.id=oi.stock_id
          WHERE oi.order_id=result GROUP BY oi.stock_id,s.unit) d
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
-- Legacy commands cannot reinterpret measured quantities or rates.
-- +goose StatementBegin
CREATE FUNCTION inventory.is_variable_offer(target_store bigint,target_item bigint) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT EXISTS(SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
   WHERE i.store_id=target_store AND i.id=target_item);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.is_variable_offer(bigint,bigint) FROM PUBLIC,scope_runtime;

ALTER FUNCTION catalog.create_shared_catalogue_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, unit text, price bigint, currency text, quantity integer, available boolean) RENAME TO create_shared_catalogue_offer_legacy;
REVOKE ALL ON FUNCTION catalog.create_shared_catalogue_offer_legacy(subject uuid, target_store bigint, variant bigint, request_key uuid, unit text, price bigint, currency text, quantity integer, available boolean) FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION catalog.create_shared_catalogue_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, unit text, price bigint, currency text, quantity integer, available boolean) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF EXISTS(SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id WHERE i.store_id=target_store AND i.request_id=request_key) THEN RETURN '404'::jsonb; END IF;
 RETURN catalog.create_shared_catalogue_offer_legacy(subject,target_store,variant,request_key,unit,price,currency,quantity,available);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.create_shared_catalogue_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, unit text, price bigint, currency text, quantity integer, available boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.create_shared_catalogue_offer(subject uuid, target_store bigint, variant bigint, request_key uuid, unit text, price bigint, currency text, quantity integer, available boolean) TO scope_runtime;

ALTER FUNCTION catalog.create_shared_offer(subject uuid, target_store bigint, target_item bigint, request_key uuid, expected bigint, item_price bigint, item_currency text, item_available boolean) RENAME TO create_shared_offer_legacy;
REVOKE ALL ON FUNCTION catalog.create_shared_offer_legacy(subject uuid, target_store bigint, target_item bigint, request_key uuid, expected bigint, item_price bigint, item_currency text, item_available boolean) FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION catalog.create_shared_offer(subject uuid, target_store bigint, target_item bigint, request_key uuid, expected bigint, item_price bigint, item_currency text, item_available boolean) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_item) THEN RETURN 0; END IF;
 RETURN catalog.create_shared_offer_legacy(subject,target_store,target_item,request_key,expected,item_price,item_currency,item_available);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.create_shared_offer(subject uuid, target_store bigint, target_item bigint, request_key uuid, expected bigint, item_price bigint, item_currency text, item_available boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.create_shared_offer(subject uuid, target_store bigint, target_item bigint, request_key uuid, expected bigint, item_price bigint, item_currency text, item_available boolean) TO scope_runtime;

ALTER FUNCTION catalog.save_bundle_recipe(subject uuid, target_store bigint, request_key uuid, recipe_name text, items bigint[], units integer[]) RENAME TO save_bundle_recipe_legacy;
REVOKE ALL ON FUNCTION catalog.save_bundle_recipe_legacy(subject uuid, target_store bigint, request_key uuid, recipe_name text, items bigint[], units integer[]) FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION catalog.save_bundle_recipe(subject uuid, target_store bigint, request_key uuid, recipe_name text, items bigint[], units integer[]) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF EXISTS(SELECT FROM unnest(items) x WHERE inventory.is_variable_offer(target_store,x)) THEN RETURN '404'::jsonb; END IF;
 RETURN catalog.save_bundle_recipe_legacy(subject,target_store,request_key,recipe_name,items,units);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.save_bundle_recipe(subject uuid, target_store bigint, request_key uuid, recipe_name text, items bigint[], units integer[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.save_bundle_recipe(subject uuid, target_store bigint, request_key uuid, recipe_name text, items bigint[], units integer[]) TO scope_runtime;

ALTER FUNCTION catalog.update_item(subject uuid, target_store bigint, target_item bigint, expected bigint, item_title text, item_unit text, item_price bigint, item_currency text, item_stock integer, item_available boolean) RENAME TO update_item_legacy;
REVOKE ALL ON FUNCTION catalog.update_item_legacy(subject uuid, target_store bigint, target_item bigint, expected bigint, item_title text, item_unit text, item_price bigint, item_currency text, item_stock integer, item_available boolean) FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION catalog.update_item(subject uuid, target_store bigint, target_item bigint, expected bigint, item_title text, item_unit text, item_price bigint, item_currency text, item_stock integer, item_available boolean) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_item) THEN RETURN 0; END IF;
 RETURN catalog.update_item_legacy(subject,target_store,target_item,expected,item_title,item_unit,item_price,item_currency,item_stock,item_available);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.update_item(subject uuid, target_store bigint, target_item bigint, expected bigint, item_title text, item_unit text, item_price bigint, item_currency text, item_stock integer, item_available boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.update_item(subject uuid, target_store bigint, target_item bigint, expected bigint, item_title text, item_unit text, item_price bigint, item_currency text, item_stock integer, item_available boolean) TO scope_runtime;

ALTER FUNCTION inventory.adjust_stock_lot(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, target_lot uuid, expected integer, units integer, reason text) RENAME TO adjust_stock_lot_legacy;
REVOKE ALL ON FUNCTION inventory.adjust_stock_lot_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, target_lot uuid, expected integer, units integer, reason text) FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION inventory.adjust_stock_lot(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, target_lot uuid, expected integer, units integer, reason text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.adjust_stock_lot_legacy(subject,target_store,target_offer,request_key,target_stock,target_lot,expected,units,reason);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.adjust_stock_lot(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, target_lot uuid, expected integer, units integer, reason text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.adjust_stock_lot(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, target_lot uuid, expected integer, units integer, reason text) TO scope_runtime;

ALTER FUNCTION inventory.approve_stock_count(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, lot uuid, lot_count boolean, expected bigint, physical integer, reason text) RENAME TO approve_stock_count_legacy;
REVOKE ALL ON FUNCTION inventory.approve_stock_count_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, lot uuid, lot_count boolean, expected bigint, physical integer, reason text) FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION inventory.approve_stock_count(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, lot uuid, lot_count boolean, expected bigint, physical integer, reason text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.approve_stock_count_legacy(subject,target_store,target_offer,request_key,target_stock,branch,lot,lot_count,expected,physical,reason);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.approve_stock_count(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, lot uuid, lot_count boolean, expected bigint, physical integer, reason text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.approve_stock_count(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, lot uuid, lot_count boolean, expected bigint, physical integer, reason text) TO scope_runtime;

ALTER FUNCTION inventory.assemble_bundle_at_location(subject uuid, target_store bigint, request_key uuid, recipe uuid, output_item bigint, bundles integer, output_code text, branch uuid) RENAME TO assemble_bundle_at_location_legacy;
REVOKE ALL ON FUNCTION inventory.assemble_bundle_at_location_legacy(subject uuid, target_store bigint, request_key uuid, recipe uuid, output_item bigint, bundles integer, output_code text, branch uuid) FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION inventory.assemble_bundle_at_location(subject uuid, target_store bigint, request_key uuid, recipe uuid, output_item bigint, bundles integer, output_code text, branch uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,output_item) OR EXISTS(SELECT FROM catalog.bundle_recipe_components c WHERE c.recipe_id=recipe AND inventory.is_variable_offer(target_store,c.item_id)) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.assemble_bundle_at_location_legacy(subject,target_store,request_key,recipe,output_item,bundles,output_code,branch);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.assemble_bundle_at_location(subject uuid, target_store bigint, request_key uuid, recipe uuid, output_item bigint, bundles integer, output_code text, branch uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.assemble_bundle_at_location(subject uuid, target_store bigint, request_key uuid, recipe uuid, output_item bigint, bundles integer, output_code text, branch uuid) TO scope_runtime;

ALTER FUNCTION inventory.cancel_purchase_order(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, expected_units integer) RENAME TO cancel_purchase_order_legacy;
REVOKE ALL ON FUNCTION inventory.cancel_purchase_order_legacy(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, expected_units integer) FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION inventory.cancel_purchase_order(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, expected_units integer) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.cancel_purchase_order_legacy(subject,target_store,target_offer,order_key,request_key,target_stock,expected_units);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.cancel_purchase_order(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, expected_units integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.cancel_purchase_order(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, expected_units integer) TO scope_runtime;

ALTER FUNCTION inventory.count_branch_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, expected_movement bigint, physical integer) RENAME TO count_branch_stock_legacy;
REVOKE ALL ON FUNCTION inventory.count_branch_stock_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, expected_movement bigint, physical integer) FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION inventory.count_branch_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, expected_movement bigint, physical integer) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.count_branch_stock_legacy(subject,target_store,target_offer,request_key,target_stock,branch,expected_movement,physical);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.count_branch_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, expected_movement bigint, physical integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.count_branch_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, expected_movement bigint, physical integer) TO scope_runtime;

ALTER FUNCTION inventory.count_central_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, expected_movement bigint, physical integer) RENAME TO count_central_stock_legacy;
REVOKE ALL ON FUNCTION inventory.count_central_stock_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, expected_movement bigint, physical integer) FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION inventory.count_central_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, expected_movement bigint, physical integer) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.count_central_stock_legacy(subject,target_store,target_offer,request_key,target_stock,expected_movement,physical);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.count_central_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, expected_movement bigint, physical integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.count_central_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, expected_movement bigint, physical integer) TO scope_runtime;

ALTER FUNCTION inventory.create_purchase_order(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier_name text, units integer) RENAME TO create_purchase_order_legacy;
REVOKE ALL ON FUNCTION inventory.create_purchase_order_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier_name text, units integer) FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION inventory.create_purchase_order(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier_name text, units integer) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.create_purchase_order_legacy(subject,target_store,target_offer,request_key,supplier_name,units);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.create_purchase_order(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier_name text, units integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.create_purchase_order(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier_name text, units integer) TO scope_runtime;

ALTER FUNCTION inventory.create_reviewed_purchase(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier uuid, supplier_name text, units integer, expected_stock uuid, expected_epoch bigint) RENAME TO create_reviewed_purchase_legacy;
REVOKE ALL ON FUNCTION inventory.create_reviewed_purchase_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier uuid, supplier_name text, units integer, expected_stock uuid, expected_epoch bigint) FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION inventory.create_reviewed_purchase(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier uuid, supplier_name text, units integer, expected_stock uuid, expected_epoch bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.create_reviewed_purchase_legacy(subject,target_store,target_offer,request_key,supplier,supplier_name,units,expected_stock,expected_epoch);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.create_reviewed_purchase(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier uuid, supplier_name text, units integer, expected_stock uuid, expected_epoch bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.create_reviewed_purchase(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier uuid, supplier_name text, units integer, expected_stock uuid, expected_epoch bigint) TO scope_runtime;

ALTER FUNCTION inventory.create_supplier_purchase(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier uuid, supplier_name text, units integer) RENAME TO create_supplier_purchase_legacy;
REVOKE ALL ON FUNCTION inventory.create_supplier_purchase_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier uuid, supplier_name text, units integer) FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION inventory.create_supplier_purchase(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier uuid, supplier_name text, units integer) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.create_supplier_purchase_legacy(subject,target_store,target_offer,request_key,supplier,supplier_name,units);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.create_supplier_purchase(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier uuid, supplier_name text, units integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.create_supplier_purchase(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier uuid, supplier_name text, units integer) TO scope_runtime;

ALTER FUNCTION inventory.receive_branch_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) RENAME TO receive_branch_stock_legacy;
REVOKE ALL ON FUNCTION inventory.receive_branch_stock_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION inventory.receive_branch_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.receive_branch_stock_legacy(subject,target_store,target_offer,request_key,target_stock,branch,units,delivery_reference);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.receive_branch_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.receive_branch_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) TO scope_runtime;

ALTER FUNCTION inventory.receive_purchase_lot(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text, code text, expiry date) RENAME TO receive_purchase_lot_legacy;
REVOKE ALL ON FUNCTION inventory.receive_purchase_lot_legacy(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text, code text, expiry date) FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION inventory.receive_purchase_lot(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text, code text, expiry date) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.receive_purchase_lot_legacy(subject,target_store,target_offer,order_key,request_key,target_stock,branch,units,delivery_reference,code,expiry);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.receive_purchase_lot(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text, code text, expiry date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.receive_purchase_lot(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text, code text, expiry date) TO scope_runtime;

ALTER FUNCTION inventory.receive_purchase_order(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) RENAME TO receive_purchase_order_legacy;
REVOKE ALL ON FUNCTION inventory.receive_purchase_order_legacy(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION inventory.receive_purchase_order(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.receive_purchase_order_legacy(subject,target_store,target_offer,order_key,request_key,target_stock,branch,units,delivery_reference);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.receive_purchase_order(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.receive_purchase_order(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) TO scope_runtime;

ALTER FUNCTION inventory.receive_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, units integer, delivery_reference text) RENAME TO receive_stock_legacy;
REVOKE ALL ON FUNCTION inventory.receive_stock_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, units integer, delivery_reference text) FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION inventory.receive_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, units integer, delivery_reference text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.receive_stock_legacy(subject,target_store,target_offer,request_key,target_stock,units,delivery_reference);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.receive_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, units integer, delivery_reference text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.receive_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, units integer, delivery_reference text) TO scope_runtime;

ALTER FUNCTION inventory.record_stock_shipment_lot(subject uuid, target_store bigint, target_offer bigint, request_key uuid, shipment_key uuid, target_stock uuid, branch uuid, action text, units integer, reference text, lot uuid, untracked boolean) RENAME TO record_stock_shipment_lot_legacy;
REVOKE ALL ON FUNCTION inventory.record_stock_shipment_lot_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, shipment_key uuid, target_stock uuid, branch uuid, action text, units integer, reference text, lot uuid, untracked boolean) FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION inventory.record_stock_shipment_lot(subject uuid, target_store bigint, target_offer bigint, request_key uuid, shipment_key uuid, target_stock uuid, branch uuid, action text, units integer, reference text, lot uuid, untracked boolean) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.record_stock_shipment_lot_legacy(subject,target_store,target_offer,request_key,shipment_key,target_stock,branch,action,units,reference,lot,untracked);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.record_stock_shipment_lot(subject uuid, target_store bigint, target_offer bigint, request_key uuid, shipment_key uuid, target_stock uuid, branch uuid, action text, units integer, reference text, lot uuid, untracked boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.record_stock_shipment_lot(subject uuid, target_store bigint, target_offer bigint, request_key uuid, shipment_key uuid, target_stock uuid, branch uuid, action text, units integer, reference text, lot uuid, untracked boolean) TO scope_runtime;

ALTER FUNCTION inventory.reject_purchase_delivery(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, units integer, delivery_reference text, delivery_reason text) RENAME TO reject_purchase_delivery_legacy;
REVOKE ALL ON FUNCTION inventory.reject_purchase_delivery_legacy(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, units integer, delivery_reference text, delivery_reason text) FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION inventory.reject_purchase_delivery(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, units integer, delivery_reference text, delivery_reason text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.reject_purchase_delivery_legacy(subject,target_store,target_offer,order_key,request_key,target_stock,units,delivery_reference,delivery_reason);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.reject_purchase_delivery(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, units integer, delivery_reference text, delivery_reason text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.reject_purchase_delivery(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, units integer, delivery_reference text, delivery_reason text) TO scope_runtime;

ALTER FUNCTION inventory.transfer_branch_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, branch uuid, flow text, units integer, expected bigint) RENAME TO transfer_branch_stock_legacy;
REVOKE ALL ON FUNCTION inventory.transfer_branch_stock_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, branch uuid, flow text, units integer, expected bigint) FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION inventory.transfer_branch_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, branch uuid, flow text, units integer, expected bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.transfer_branch_stock_legacy(subject,target_store,target_offer,request_key,branch,flow,units,expected);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.transfer_branch_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, branch uuid, flow text, units integer, expected bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.transfer_branch_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, branch uuid, flow text, units integer, expected bigint) TO scope_runtime;
-- The old checkout signature delegates to the same owner without typed intent.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.create_order_on_stock(
 subject uuid,target_store bigint,request_key uuid,item_ids bigint[],quantities integer[],
 req_handover_method text,req_service_area_id bigint,req_delivery_address text,
 req_recipient_name text,req_stock_branch uuid)
RETURNS bigint LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT commerce.create_order_on_stock_typed(subject,target_store,request_key,item_ids,quantities,
   req_handover_method,req_service_area_id,req_delivery_address,req_recipient_name,req_stock_branch,
   NULL,NULL,NULL,NULL);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_order_on_stock_typed(uuid,bigint,uuid,bigint[],integer[],text,bigint,text,text,uuid,text,bigint,bigint,text)
 FROM PUBLIC,scope_runtime;

-- The bounded measured path supports wallet pickup only. A failed tender
-- check rolls back the order, stock, lots, and captured terms together.
-- +goose StatementBegin
CREATE FUNCTION commerce.create_measured_pickup_order(
 subject uuid,target_store bigint,request_key uuid,item bigint,kind text,requested_base integer,
 expected_revision bigint,expected_rate bigint,expected_currency text,pickup_branch uuid,pickup_revision bigint,
 central_pickup jsonb)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE existing bigint; result bigint; pickup jsonb; person bigint; mode text;
BEGIN
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
  OR item IS NULL OR item NOT BETWEEN 1 AND 9007199254740991
  OR target_store IS NULL OR target_store NOT BETWEEN 1 AND 9007199254740991
  OR kind IS NULL OR kind NOT IN ('mass','volume','length')
  OR requested_base IS NULL OR requested_base<1 OR expected_revision IS NULL OR expected_revision<1
  OR expected_rate IS NULL OR expected_rate NOT BETWEEN 0 AND 9007199254740991
  OR expected_currency IS NULL OR expected_currency !~ '^[A-Z]{3}$'
  OR catalog.measured_price_minor(expected_rate,requested_base) IS NULL
  OR (pickup_branch IS NULL)<>(pickup_revision IS NULL)
  OR (pickup_branch IS NOT NULL AND pickup_revision<1)
  OR (pickup_branch IS NULL)=(central_pickup IS NULL)
  OR (central_pickup IS NOT NULL AND (
    jsonb_typeof(central_pickup) IS DISTINCT FROM 'object'
    OR jsonb_typeof(central_pickup->'name') IS DISTINCT FROM 'string'
    OR jsonb_typeof(central_pickup->'city') IS DISTINCT FROM 'string'
    OR jsonb_typeof(central_pickup->'address') IS DISTINCT FROM 'string'
    OR char_length(central_pickup->>'name') NOT BETWEEN 1 AND 100
    OR char_length(central_pickup->>'city') NOT BETWEEN 1 AND 80
    OR char_length(central_pickup->>'address') NOT BETWEEN 1 AND 240
    OR central_pickup IS DISTINCT FROM jsonb_build_object('name',central_pickup->>'name',
       'city',central_pickup->>'city','address',central_pickup->>'address')
  ))
 THEN RETURN -2; END IF;
 SELECT l.person_id INTO person FROM identity.identity_links l JOIN identity.people p ON p.id=l.person_id
 WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
 IF NOT FOUND THEN RETURN -4; END IF;
 -- Recheck the canonical durable intent under the same Person lock even for
 -- direct database callers. The generic guard remains the HTTP transaction's
 -- first fence. A saved request cannot be repurposed for a different measure.
 IF EXISTS(SELECT FROM commerce.checkout_attempts a WHERE a.request_id=request_key AND
   (a.customer_person_id<>person OR a.reviewed_body->>'storeId' IS DISTINCT FROM target_store::text
    OR a.reviewed_body->>'requestId' IS DISTINCT FROM request_key::text
    OR a.reviewed_body->>'handoverMethod' IS DISTINCT FROM 'pickup'
    OR coalesce(a.reviewed_body->>'paymentMode','wallet')<>'wallet'
    OR a.reviewed_body ? 'couponCode' OR a.reviewed_body ? 'deliveryDestination'
    OR a.reviewed_body ? 'deliverySource' OR a.reviewed_body ? 'savedAddressId'
    OR jsonb_typeof(a.reviewed_body->'items') IS DISTINCT FROM 'array'
    OR CASE WHEN jsonb_typeof(a.reviewed_body->'items')='array' THEN jsonb_array_length(a.reviewed_body->'items') ELSE -1 END<>1
    OR a.reviewed_body#>>'{items,0,itemId}' IS DISTINCT FROM item::text
    OR a.reviewed_body#>>'{items,0,quantity}' IS DISTINCT FROM '1'
    OR a.reviewed_body#>>'{items,0,expected,unit}' IS DISTINCT FROM
       (requested_base::text||' '||inventory.measured_base_unit(kind))
    OR a.reviewed_body#>>'{items,0,expected,priceMinor}' IS DISTINCT FROM
       catalog.measured_price_minor(expected_rate,requested_base)::text
    OR a.reviewed_body#>>'{items,0,expected,currency}' IS DISTINCT FROM expected_currency
    OR a.reviewed_body#>'{items,0,measuredQuantity}' IS DISTINCT FROM
       jsonb_build_object('kind',kind,'baseUnit',inventory.measured_base_unit(kind),
         'requestedBase',requested_base,'basisBase',1000,'rateMinor',expected_rate,
         'currency',expected_currency,'offerRevision',expected_revision::text,
         'amountMinor',catalog.measured_price_minor(expected_rate,requested_base))
    OR a.reviewed_body#>>'{pickupSelection,branchId}' IS DISTINCT FROM pickup_branch::text
    OR a.reviewed_body#>>'{pickupSelection,revision}' IS DISTINCT FROM pickup_revision::text
    OR a.reviewed_body->'centralPickup' IS DISTINCT FROM central_pickup))
 THEN RETURN -1; END IF;
 IF NOT EXISTS(SELECT FROM commerce.checkout_attempts a WHERE a.request_id=request_key)
  AND EXISTS(SELECT FROM commerce.checkout_attempts a WHERE a.customer_person_id=person AND NOT a.closed
    AND (a.reviewed_body->>'storeId'=target_store::text OR a.reviewed_body->>'storeId' IS NULL))
 THEN RETURN -1; END IF;
 existing:=commerce.customer_order_request(subject,request_key);
 -- Go uses guard_checkout_attempt in the same transaction. A closed attempt
 -- must also remain fenced at this owner if a delayed command arrives.
 IF existing=0 AND EXISTS(SELECT FROM commerce.checkout_attempts
   WHERE request_id=request_key AND closed) THEN RETURN -1; END IF;
 IF existing>0 THEN
  SELECT location INTO pickup FROM commerce.order_pickup_locations WHERE order_id=existing;
  IF (pickup->>'branchId') IS DISTINCT FROM pickup_branch::text
   OR (pickup->>'revision') IS DISTINCT FROM pickup_revision::text
   OR (central_pickup IS NOT NULL AND pickup IS DISTINCT FROM central_pickup)
  THEN RETURN -1; END IF;
 ELSIF pickup_branch IS NOT NULL THEN
  PERFORM 1 FROM merchants.store_branches b
  JOIN geography.service_areas sa ON sa.id=b.service_area_id AND sa.active
  JOIN geography.cities c ON c.id=sa.city_id AND c.active
  WHERE b.store_id=target_store AND b.id=pickup_branch AND b.enabled AND b.pickup_public
    AND b.revision=pickup_revision FOR SHARE OF b,sa,c;
  IF NOT FOUND THEN RETURN -1; END IF;
  SELECT location INTO pickup FROM merchants.available_pickup_branches
   WHERE store_id=target_store AND id=pickup_branch;
  IF NOT FOUND THEN RETURN -1; END IF;
 ELSE
  -- Pin the published central destination while the shared order owner
  -- validates availability and reserves stock. Replays use the stored snapshot.
  SELECT jsonb_build_object('name',s.name,'city',d.city,'address',d.address)
   INTO pickup FROM merchants.stores s
   JOIN merchants.store_drafts d ON d.store_id=s.id AND d.stage='published'
   WHERE s.id=target_store FOR SHARE OF s,d;
  IF NOT FOUND OR pickup IS DISTINCT FROM central_pickup THEN RETURN -1; END IF;
 END IF;
 result:=commerce.create_order_on_stock_typed(subject,target_store,request_key,ARRAY[item],
  ARRAY[requested_base],'pickup',NULL,NULL,NULL,pickup_branch,kind,expected_revision,expected_rate,expected_currency);
 IF result<=0 THEN RETURN result; END IF;
 -- Compare the reviewed title with the immutable line, including replay.
 -- Raising here rolls back any newly created order and inventory effects.
 IF EXISTS(SELECT FROM commerce.checkout_attempts a WHERE a.request_id=request_key AND
   a.reviewed_body#>>'{items,0,expected,title}' IS DISTINCT FROM
   (SELECT oi.title FROM commerce.order_items oi WHERE oi.order_id=result AND oi.item_id=item))
 THEN RAISE EXCEPTION 'Measured review title changed' USING ERRCODE='BM002'; END IF;
 SELECT coalesce(v.payment_mode,'wallet') INTO mode FROM finance.order_commission_terms t
 LEFT JOIN finance.store_agreement_versions v ON v.id=t.agreement_version_id WHERE t.order_id=result;
 IF mode IS DISTINCT FROM 'wallet' OR EXISTS(SELECT FROM finance.order_tenders WHERE order_id=result)
  OR EXISTS(SELECT FROM promotions.order_redemptions WHERE order_id=result)
 THEN RAISE EXCEPTION 'Unsupported measured payment terms' USING ERRCODE='BM001'; END IF;
 IF existing=0 AND pickup IS NOT NULL THEN
  INSERT INTO commerce.order_pickup_locations(order_id,location) VALUES(result,pickup);
 END IF;
 RETURN result;
EXCEPTION WHEN SQLSTATE 'BM001' THEN RETURN -3;
 WHEN SQLSTATE 'BM002' THEN RETURN -1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_measured_pickup_order(uuid,bigint,uuid,bigint,text,integer,bigint,bigint,text,uuid,bigint,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION commerce.create_measured_pickup_order(uuid,bigint,uuid,bigint,text,integer,bigint,bigint,text,uuid,bigint,jsonb) TO scope_runtime;

-- Explicit creation uses the existing authorized shared Catalogue creator.
-- Only newly created stock can acquire a variable identity.
-- +goose StatementBegin
CREATE FUNCTION catalog.create_variable_sale_offer(
 subject uuid,target_store bigint,variant bigint,request_key uuid,kind text,rate bigint,currency text,
 available_base integer,available boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.create_variable_sale_offer(uuid,bigint,bigint,uuid,text,bigint,text,integer,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.create_variable_sale_offer(uuid,bigint,bigint,uuid,text,bigint,text,integer,boolean) TO scope_runtime;

CREATE TABLE catalog.variable_offer_update_receipts (
 request_id uuid PRIMARY KEY,actor_id bigint NOT NULL REFERENCES identity.people(id),
 store_id bigint NOT NULL,item_id bigint NOT NULL REFERENCES catalog.store_items(id),
 expected_revision bigint NOT NULL CHECK(expected_revision>0),kind text NOT NULL CHECK(kind IN ('mass','volume','length')),
 rate_minor bigint NOT NULL CHECK(rate_minor BETWEEN 0 AND 9007199254740991),
 currency text NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),available boolean NOT NULL,
 result_revision bigint NOT NULL CHECK(result_revision>0)
);
REVOKE ALL ON catalog.variable_offer_update_receipts FROM PUBLIC,scope_runtime;
CREATE TRIGGER immutable_variable_offer_update BEFORE UPDATE OR DELETE ON catalog.variable_offer_update_receipts
 FOR EACH ROW EXECUTE FUNCTION commerce.preserve_measured_evidence();

-- +goose StatementBegin
CREATE FUNCTION catalog.update_variable_sale_offer(subject uuid,target_store bigint,target_item bigint,request_key uuid,
 expected_revision bigint,kind text,rate bigint,currency text,available boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.update_variable_sale_offer(uuid,bigint,bigint,uuid,bigint,text,bigint,text,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.update_variable_sale_offer(uuid,bigint,bigint,uuid,bigint,text,bigint,text,boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.owner_variable_offer(subject uuid,target_store bigint,target_item bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION catalog.owner_variable_offer(uuid,bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.owner_variable_offer(uuid,bigint,bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.public_variable_offer(target_store bigint,target_item bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION catalog.public_variable_offer(bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.public_variable_offer(bigint,bigint) TO scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION catalog.public_variable_offers(target_store bigint,after_id bigint,code text)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION catalog.public_variable_offers(bigint,bigint,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.public_variable_offers(bigint,bigint,text) TO scope_runtime;

-- Owner pagination includes disabled offers so they can be recovered later.
-- +goose StatementBegin
CREATE FUNCTION catalog.owner_variable_offers(subject uuid,target_store bigint,after_id bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT coalesce(jsonb_agg(page.offer ORDER BY page.id),'[]'::jsonb)
 FROM (SELECT o.id,catalog.owner_variable_offer(subject,target_store,o.id) AS offer
  FROM catalog.owner_items_all o JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
  JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
  WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id>after_id
  ORDER BY o.id LIMIT 24) page;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.owner_variable_offers(uuid,bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.owner_variable_offers(uuid,bigint,bigint) TO scope_runtime;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.public_gtin_catalogue(target bigint, code text, include_pickup boolean)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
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
CREATE OR REPLACE FUNCTION catalog.public_catalogue_with_pickup(target bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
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
CREATE OR REPLACE FUNCTION catalog.public_catalogue_selection(target bigint, after_id bigint, wanted bigint[])
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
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
-- Inventory commands for measured stock use base units and the same inventory
-- owner, receipts, locks, counts and movement ledger as ordinary stock.
-- +goose StatementBegin
CREATE FUNCTION inventory.measured_stock_locations(subject uuid,target_store bigint,target_offer bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('storeId',o.store_id,'itemId',o.id,'stockId',s.id,'unit',s.unit,
      'kind',v.kind,'baseUnit',inventory.measured_base_unit(v.kind),'basisBase',v.basis_base,
      'availableQty',s.available_qty,'revision',o.revision::text,
      'branches',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',b.id,'name',b.name,'enabled',b.enabled,
            'availableQty',coalesce(bs.available_qty,0),
            'heldQty',(SELECT coalesce(sum(r.quantity::numeric),0)::text FROM inventory.reservations r
                       WHERE r.stock_id=bs.id AND r.state='held'),
            'countBasis',CASE WHEN bs.id IS NULL THEN NULL ELSE jsonb_build_object('stockId',bs.id,
              'expectedMovement',(SELECT max(m.id)::text FROM inventory.movements m WHERE m.stock_id=bs.id)) END)
          ORDER BY b.name,b.id),'[]'::jsonb)
          FROM merchants.store_branches b
          LEFT JOIN inventory.stock bs ON bs.parent_stock_id=s.id AND bs.branch_id=b.id
          WHERE b.store_id=o.store_id),
      'lastTransfer',(SELECT t.receipt FROM inventory.branch_transfers t WHERE t.stock_id=s.id
               ORDER BY t.sequence_id DESC LIMIT 1))
 FROM catalog.owner_items_all o JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
 JOIN inventory.stock s ON s.id=i.stock_id JOIN inventory.variable_sale_units v ON v.stock_id=s.id
 WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id=target_offer;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.measured_stock_locations(uuid,bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.measured_stock_locations(uuid,bigint,bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.receive_measured_stock(subject uuid,target_store bigint,target_offer bigint,kind text,
 request_key uuid,target_stock uuid,units integer,delivery_reference text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF NOT EXISTS(SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
   WHERE i.store_id=target_store AND i.id=target_offer AND v.kind=$4) THEN RETURN '404'::jsonb; END IF;
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.receipt:'||request_key::text,0));
 IF EXISTS(SELECT FROM inventory.measured_receipt_lots WHERE receipt_id=request_key)
 THEN RETURN '409'::jsonb; END IF;
 RETURN inventory.receive_stock_legacy(subject,target_store,target_offer,request_key,target_stock,units,delivery_reference);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.receive_measured_stock(uuid,bigint,bigint,text,uuid,uuid,integer,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.receive_measured_stock(uuid,bigint,bigint,text,uuid,uuid,integer,text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.transfer_measured_branch_stock(subject uuid,target_store bigint,target_offer bigint,kind text,
 request_key uuid,branch uuid,flow text,units integer,expected bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF NOT EXISTS(SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
   WHERE i.store_id=target_store AND i.id=target_offer AND v.kind=$4) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.transfer_branch_stock_legacy(subject,target_store,target_offer,request_key,branch,flow,units,expected);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.transfer_measured_branch_stock(uuid,bigint,bigint,text,uuid,uuid,text,integer,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.transfer_measured_branch_stock(uuid,bigint,bigint,text,uuid,uuid,text,integer,bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.count_measured_central_stock(subject uuid,target_store bigint,target_offer bigint,kind text,
 request_key uuid,target_stock uuid,expected_movement bigint,physical integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF NOT EXISTS(SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
   WHERE i.store_id=target_store AND i.id=target_offer AND v.kind=$4) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.count_central_stock_legacy(subject,target_store,target_offer,request_key,target_stock,expected_movement,physical);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.count_measured_central_stock(uuid,bigint,bigint,text,uuid,uuid,bigint,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.count_measured_central_stock(uuid,bigint,bigint,text,uuid,uuid,bigint,integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.count_measured_branch_stock(subject uuid,target_store bigint,target_offer bigint,kind text,
 request_key uuid,target_stock uuid,branch uuid,expected_movement bigint,physical integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF NOT EXISTS(SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
   WHERE i.store_id=target_store AND i.id=target_offer AND v.kind=$4) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.count_branch_stock_legacy(subject,target_store,target_offer,request_key,target_stock,branch,expected_movement,physical);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.count_measured_branch_stock(uuid,bigint,bigint,text,uuid,uuid,uuid,bigint,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.count_measured_branch_stock(uuid,bigint,bigint,text,uuid,uuid,uuid,bigint,integer) TO scope_runtime;

-- Physical corrections and counts preserve the same immutable inventory receipts.
-- +goose StatementBegin
CREATE FUNCTION inventory.adjust_measured_stock_lot(subject uuid,target_store bigint,target_offer bigint,kind text,
 request_key uuid,target_stock uuid,target_lot uuid,expected integer,units integer,reason text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS(
  SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
  WHERE i.store_id=target_store AND i.id=target_offer AND v.kind=$4) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.adjust_stock_lot_legacy(subject,target_store,target_offer,request_key,target_stock,target_lot,expected,units,reason);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.adjust_measured_stock_lot(uuid,bigint,bigint,text,uuid,uuid,uuid,integer,integer,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.adjust_measured_stock_lot(uuid,bigint,bigint,text,uuid,uuid,uuid,integer,integer,text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.approve_measured_stock_count(subject uuid,target_store bigint,target_offer bigint,kind text,
 request_key uuid,target_stock uuid,branch uuid,lot uuid,lot_count boolean,expected bigint,physical integer,reason text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS(
  SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
  WHERE i.store_id=target_store AND i.id=target_offer AND v.kind=$4) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.approve_stock_count_legacy(subject,target_store,target_offer,request_key,target_stock,branch,lot,lot_count,expected,physical,reason);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.approve_measured_stock_count(uuid,bigint,bigint,text,uuid,uuid,uuid,uuid,boolean,bigint,integer,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.approve_measured_stock_count(uuid,bigint,bigint,text,uuid,uuid,uuid,uuid,boolean,bigint,integer,text) TO scope_runtime;
-- A direct measured receipt may identify a physical lot. The existing lot
-- allocation trigger maintains the same FEFO balances as purchase receipts.
CREATE TABLE inventory.measured_receipt_lots (
 receipt_id uuid PRIMARY KEY REFERENCES inventory.stock_receipts(request_id),
 store_id bigint NOT NULL,stock_id uuid NOT NULL REFERENCES inventory.stock(id),
 lot_code text NOT NULL CHECK(char_length(lot_code) BETWEEN 1 AND 80 AND lot_code=btrim(lot_code) AND lot_code !~ '[[:cntrl:]]'),
 expires_on date CHECK(expires_on IS NULL OR expires_on BETWEEN DATE '1900-01-01' AND DATE '2090-12-31')
);
REVOKE ALL ON inventory.measured_receipt_lots FROM PUBLIC,scope_runtime;
CREATE TRIGGER immutable_measured_receipt_lot BEFORE UPDATE OR DELETE ON inventory.measured_receipt_lots
 FOR EACH ROW EXECUTE FUNCTION commerce.preserve_measured_evidence();
CREATE TRIGGER measured_receipt_lot_balance AFTER INSERT ON inventory.measured_receipt_lots
 FOR EACH ROW EXECUTE FUNCTION inventory.record_received_lot();

-- +goose StatementBegin
CREATE FUNCTION inventory.receive_measured_lot(subject uuid,target_store bigint,target_offer bigint,kind text,
 request_key uuid,target_stock uuid,units integer,delivery_reference text,code text,expiry date)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE prior inventory.measured_receipt_lots%ROWTYPE; result jsonb; receipt inventory.stock_receipts%ROWTYPE;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
  OR code IS NULL OR char_length(code) NOT BETWEEN 1 AND 80 OR code<>btrim(code) OR code ~ '[[:cntrl:]]'
  OR (expiry IS NOT NULL AND expiry NOT BETWEEN DATE '1900-01-01' AND DATE '2090-12-31')
 THEN RETURN '400'::jsonb; END IF;
 IF NOT EXISTS(SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
   WHERE i.store_id=target_store AND i.id=target_offer AND v.kind=$4 AND i.stock_id=target_stock)
 THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.receipt:'||request_key::text,0));
 SELECT * INTO prior FROM inventory.measured_receipt_lots WHERE receipt_id=request_key;
 IF FOUND THEN
  IF (prior.store_id,prior.stock_id,prior.lot_code,prior.expires_on)
    IS DISTINCT FROM (target_store,target_stock,code,expiry) THEN RETURN '409'::jsonb; END IF;
 ELSE
  IF EXISTS(SELECT FROM inventory.stock_receipts WHERE request_id=request_key)
    OR (expiry IS NOT NULL AND expiry<timezone('Asia/Aden',clock_timestamp())::date)
  THEN RETURN '409'::jsonb; END IF;
 END IF;
 PERFORM 1 FROM inventory.stock WHERE id=target_stock FOR UPDATE;
 IF EXISTS(SELECT FROM inventory.stock_lots l WHERE l.root_stock_id=target_stock
   AND l.code=receive_measured_lot.code AND l.expires_on IS DISTINCT FROM expiry)
 THEN RETURN '409'::jsonb; END IF;
 result:=inventory.receive_stock_legacy(subject,target_store,target_offer,request_key,target_stock,units,delivery_reference);
 IF jsonb_typeof(result) IS DISTINCT FROM 'object' THEN RETURN result; END IF;
 IF prior.receipt_id IS NULL THEN
  INSERT INTO inventory.measured_receipt_lots VALUES(request_key,target_store,target_stock,code,expiry) RETURNING * INTO prior;
 END IF;
 SELECT * INTO STRICT receipt FROM inventory.stock_receipts WHERE request_id=request_key;
 RETURN jsonb_build_object('receipt',result,'lot',jsonb_build_object('requestId',request_key,
  'stockId',target_stock,'code',prior.lot_code,'expiresOn',to_char(prior.expires_on,'YYYY-MM-DD'),
  'quantity',receipt.quantity,'unit',result->>'unit'));
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.receive_measured_lot(uuid,bigint,bigint,text,uuid,uuid,integer,text,text,date) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.receive_measured_lot(uuid,bigint,bigint,text,uuid,uuid,integer,text,text,date) TO scope_runtime;

-- The same public barcode cursor and consent gate apply to measured offers.
-- +goose StatementBegin
CREATE FUNCTION catalog.marketplace_variable_barcode_offers(code text,after_id bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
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
REVOKE ALL ON FUNCTION catalog.marketplace_variable_barcode_offers(text,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.marketplace_variable_barcode_offers(text,bigint) TO scope_runtime;
-- Optional projection uses exactly the immutable captured quantity and rate.
-- +goose StatementBegin
CREATE FUNCTION commerce.measured_quantity_projection(target_order bigint,target_item bigint) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('kind',m.kind,'baseUnit',inventory.measured_base_unit(m.kind),
  'requestedBase',m.requested_base,'basisBase',m.basis_base,'rateMinor',m.rate_minor,
  'currency',m.currency,'offerRevision',m.offer_revision::text,'amountMinor',m.amount_minor)
 FROM commerce.order_measured_quantities m WHERE m.order_id=target_order AND m.item_id=target_item;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.measured_quantity_projection(bigint,bigint) FROM PUBLIC,scope_runtime;

CREATE OR REPLACE VIEW commerce.customer_order_items AS
 SELECT l.provider_subject,oi.order_id,oi.item_id,oi.title,oi.unit,oi.unit_price_minor,oi.quantity,oi.line_total_minor,
  CASE WHEN m.item_id IS NOT NULL THEN jsonb_build_object('kind',m.kind,'baseAmount',m.base_amount) END AS pack_measurement,
  CASE WHEN mq.item_id IS NOT NULL THEN jsonb_build_object('kind',mq.kind,
   'baseUnit',CASE mq.kind WHEN 'mass' THEN 'غ' WHEN 'volume' THEN 'مل' WHEN 'length' THEN 'مم' END,
   'requestedBase',mq.requested_base,'basisBase',mq.basis_base,'rateMinor',mq.rate_minor,
   'currency',mq.currency,'offerRevision',mq.offer_revision::text,'amountMinor',mq.amount_minor) END AS measured_quantity
 FROM commerce.order_items oi JOIN commerce.orders o ON o.id=oi.order_id
 JOIN identity.identity_links l ON l.person_id=o.customer_person_id
 LEFT JOIN commerce.order_pack_measurements m ON m.order_id=oi.order_id AND m.item_id=oi.item_id
 LEFT JOIN commerce.order_measured_quantities mq ON mq.order_id=oi.order_id AND mq.item_id=oi.item_id;

CREATE OR REPLACE VIEW commerce.store_order_items AS
 SELECT l.provider_subject,oi.order_id,o.store_id,oi.item_id,oi.title,oi.unit,oi.unit_price_minor,oi.quantity,oi.line_total_minor,
  CASE WHEN m.item_id IS NOT NULL THEN jsonb_build_object('kind',m.kind,'baseAmount',m.base_amount) END AS pack_measurement,
  CASE WHEN mq.item_id IS NOT NULL THEN jsonb_build_object('kind',mq.kind,
   'baseUnit',CASE mq.kind WHEN 'mass' THEN 'غ' WHEN 'volume' THEN 'مل' WHEN 'length' THEN 'مم' END,
   'requestedBase',mq.requested_base,'basisBase',mq.basis_base,'rateMinor',mq.rate_minor,
   'currency',mq.currency,'offerRevision',mq.offer_revision::text,'amountMinor',mq.amount_minor) END AS measured_quantity
 FROM commerce.order_items oi JOIN commerce.orders o ON o.id=oi.order_id
 JOIN merchants.store_owners so ON so.store_id=o.store_id
 JOIN merchants.merchants merchant ON merchant.id=so.merchant_id AND merchant.state='active'
 JOIN identity.identity_links l ON l.person_id=merchant.person_id
 JOIN identity.store_access_grants g ON g.store_id=o.store_id AND g.person_id=merchant.person_id AND g.revoked_at IS NULL
 LEFT JOIN commerce.order_pack_measurements m ON m.order_id=oi.order_id AND m.item_id=oi.item_id
 LEFT JOIN commerce.order_measured_quantities mq ON mq.order_id=oi.order_id AND mq.item_id=oi.item_id;

CREATE OR REPLACE VIEW commerce.operator_order_items AS
 SELECT oi.order_id,oi.item_id,oi.title,oi.unit,oi.unit_price_minor,oi.quantity,oi.line_total_minor,
  CASE WHEN m.item_id IS NOT NULL THEN jsonb_build_object('kind',m.kind,'baseAmount',m.base_amount) END AS pack_measurement,
  CASE WHEN mq.item_id IS NOT NULL THEN jsonb_build_object('kind',mq.kind,
   'baseUnit',CASE mq.kind WHEN 'mass' THEN 'غ' WHEN 'volume' THEN 'مل' WHEN 'length' THEN 'مم' END,
   'requestedBase',mq.requested_base,'basisBase',mq.basis_base,'rateMinor',mq.rate_minor,
   'currency',mq.currency,'offerRevision',mq.offer_revision::text,'amountMinor',mq.amount_minor) END AS measured_quantity
 FROM commerce.order_items oi
 LEFT JOIN commerce.order_pack_measurements m ON m.order_id=oi.order_id AND m.item_id=oi.item_id
 LEFT JOIN commerce.order_measured_quantities mq ON mq.order_id=oi.order_id AND mq.item_id=oi.item_id;

-- Existing inspection accepts priced sale lots only. Measured inspection
-- records the exact physical quantity separately and permits full returns only.
CREATE TABLE commerce.measured_return_receipts (
 order_id bigint NOT NULL,item_id bigint NOT NULL,kind text NOT NULL CHECK(kind IN ('mass','volume','length')),
 received_base integer NOT NULL CHECK(received_base>0),
 PRIMARY KEY(order_id,item_id),
 FOREIGN KEY(order_id,item_id) REFERENCES commerce.order_measured_quantities(order_id,item_id)
);
REVOKE ALL ON commerce.measured_return_receipts FROM PUBLIC,scope_runtime;
CREATE TRIGGER immutable_measured_return_receipt BEFORE UPDATE OR DELETE ON commerce.measured_return_receipts
 FOR EACH ROW EXECUTE FUNCTION commerce.preserve_measured_evidence();

ALTER FUNCTION commerce.record_return_inspection(uuid,bigint,bigint,bigint,text,integer,text)
 RENAME TO record_return_inspection_legacy;
REVOKE ALL ON FUNCTION commerce.record_return_inspection_legacy(uuid,bigint,bigint,bigint,text,integer,text) FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION commerce.record_return_inspection(subject uuid,target_store bigint,target_order bigint,
 target_item bigint,action text,units integer,observed_condition text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF EXISTS(SELECT FROM commerce.order_measured_quantities WHERE order_id=target_order AND item_id=target_item)
 THEN RETURN '404'::jsonb; END IF;
 RETURN commerce.record_return_inspection_legacy(subject,target_store,target_order,target_item,action,units,observed_condition);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.record_return_inspection(uuid,bigint,bigint,bigint,text,integer,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION commerce.record_return_inspection(uuid,bigint,bigint,bigint,text,integer,text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.record_measured_return_inspection(subject uuid,target_store bigint,target_order bigint,
 target_item bigint,kind text,received_base integer,action text,observed_condition text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb; m commerce.order_measured_quantities%ROWTYPE; receipt commerce.measured_return_receipts%ROWTYPE;
BEGIN
 -- Scope and lock authorization before revealing physical evidence.
 PERFORM 1 FROM commerce.orders o JOIN commerce.order_items oi ON oi.order_id=o.id AND oi.item_id=target_item
 JOIN merchants.store_owners so ON so.store_id=o.store_id
 JOIN merchants.merchants merchant ON merchant.id=so.merchant_id AND merchant.state='active'
 JOIN identity.identity_links l ON l.person_id=merchant.person_id
 JOIN identity.store_access_grants g ON g.store_id=o.store_id AND g.person_id=merchant.person_id AND g.revoked_at IS NULL
 WHERE o.id=target_order AND o.store_id=target_store AND o.status='completed' AND l.provider_subject=subject
 FOR SHARE OF o,oi,so,merchant,l,g;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO m FROM commerce.order_measured_quantities WHERE order_id=target_order AND item_id=target_item;
 IF NOT FOUND OR m.kind IS DISTINCT FROM kind OR m.requested_base IS DISTINCT FROM received_base
 THEN RETURN '404'::jsonb; END IF;
 IF action='inspect' AND NOT EXISTS(SELECT FROM commerce.measured_return_receipts mr
   WHERE mr.order_id=target_order AND mr.item_id=target_item AND mr.kind=$5 AND mr.received_base=m.requested_base)
 THEN RETURN '409'::jsonb; END IF;
 result:=commerce.record_return_inspection_legacy(subject,target_store,target_order,target_item,action,
   CASE WHEN action='receive' THEN 1 ELSE NULL END,observed_condition);
 IF jsonb_typeof(result)<>'object' THEN RETURN result; END IF;
 IF action='receive' THEN
  INSERT INTO commerce.measured_return_receipts VALUES(target_order,target_item,m.kind,m.requested_base)
   ON CONFLICT(order_id,item_id) DO NOTHING;
  SELECT * INTO STRICT receipt FROM commerce.measured_return_receipts WHERE order_id=target_order AND item_id=target_item;
  IF (receipt.kind,receipt.received_base) IS DISTINCT FROM (m.kind,m.requested_base)
  THEN RAISE EXCEPTION 'Conflicting measured return' USING ERRCODE='23514'; END IF;
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.record_measured_return_inspection(uuid,bigint,bigint,bigint,text,integer,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION commerce.record_measured_return_inspection(uuid,bigint,bigint,bigint,text,integer,text,text) TO scope_runtime;

-- Bind physical evidence into current attestations while retaining all
-- previously stored receipts and the unchanged hash for ordinary orders.
ALTER FUNCTION finance.return_evidence_snapshot(bigint,bigint) RENAME TO return_evidence_snapshot_legacy;
REVOKE ALL ON FUNCTION finance.return_evidence_snapshot_legacy(bigint,bigint) FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION finance.return_evidence_snapshot(target_order bigint,target_item bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT CASE WHEN m.item_id IS NULL THEN finance.return_evidence_snapshot_legacy(target_order,target_item)
  WHEN r.item_id IS NOT NULL AND (r.kind,r.received_base)=(m.kind,m.requested_base)
  THEN finance.return_evidence_snapshot_legacy(target_order,target_item)
   ||jsonb_build_object('measured',commerce.measured_quantity_projection(target_order,target_item),
     'measuredReceipt',jsonb_build_object('kind',r.kind,'receivedBase',r.received_base))
  ELSE NULL END
 FROM (SELECT 1) singleton
 LEFT JOIN commerce.order_measured_quantities m ON m.order_id=target_order AND m.item_id=target_item
 LEFT JOIN commerce.measured_return_receipts r ON r.order_id=m.order_id AND r.item_id=m.item_id;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.return_evidence_snapshot(bigint,bigint) FROM PUBLIC,scope_runtime;

ALTER FUNCTION finance.attest_return_coupon_evidence(uuid,bigint,bigint,text,boolean) RENAME TO attest_return_coupon_evidence_legacy;
REVOKE ALL ON FUNCTION finance.attest_return_coupon_evidence_legacy(uuid,bigint,bigint,text,boolean) FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION finance.attest_return_coupon_evidence(subject uuid,target_order bigint,target_item bigint,
 expected_version text,coupon_reviewed boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF expected_version IS NULL OR expected_version !~ '^[a-f0-9]{64}$' THEN RETURN '400'::jsonb; END IF;
 -- Scope the caller before checking which kind of order exists.
 PERFORM 1 FROM identity.identity_links l JOIN operators.operators op ON op.person_id=l.person_id AND op.state='active'
 WHERE l.provider_subject=subject FOR SHARE OF l,op;
 IF NOT FOUND THEN RETURN '403'::jsonb; END IF;
 IF EXISTS(SELECT FROM commerce.order_measured_quantities WHERE order_id=target_order)
 THEN RETURN '409'::jsonb; END IF;
 RETURN finance.attest_return_coupon_evidence_legacy(subject,target_order,target_item,expected_version,coupon_reviewed);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.attest_return_coupon_evidence(uuid,bigint,bigint,text,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.attest_return_coupon_evidence(uuid,bigint,bigint,text,boolean) TO scope_runtime;

-- A distinct command confirms that the operator reviewed the typed projection.
-- +goose StatementBegin
CREATE FUNCTION finance.attest_return_measured_evidence(subject uuid,target_order bigint,target_item bigint,
 expected_version text,reviewed_quantity jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 PERFORM 1 FROM identity.identity_links l JOIN operators.operators op ON op.person_id=l.person_id AND op.state='active'
 WHERE l.provider_subject=subject FOR SHARE OF l,op;
 IF NOT FOUND THEN RETURN '403'::jsonb; END IF;
 IF reviewed_quantity IS NULL OR reviewed_quantity IS DISTINCT FROM
   commerce.measured_quantity_projection(target_order,target_item)
 THEN RETURN '409'::jsonb; END IF;
 RETURN finance.attest_return_coupon_evidence_legacy(subject,target_order,target_item,expected_version,false);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.attest_return_measured_evidence(uuid,bigint,bigint,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.attest_return_measured_evidence(uuid,bigint,bigint,text,jsonb) TO scope_runtime;

ALTER FUNCTION finance.partial_inspected_wallet_refund_candidate(bigint,bigint) RENAME TO partial_inspected_wallet_refund_candidate_legacy;
REVOKE ALL ON FUNCTION finance.partial_inspected_wallet_refund_candidate_legacy(bigint,bigint) FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION finance.partial_inspected_wallet_refund_candidate(target_order bigint,target_item bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF EXISTS(SELECT FROM commerce.order_measured_quantities WHERE order_id=target_order)
 THEN RETURN '409'::jsonb; END IF;
 RETURN finance.partial_inspected_wallet_refund_candidate_legacy(target_order,target_item);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.partial_inspected_wallet_refund_candidate(bigint,bigint) FROM PUBLIC,scope_runtime;
