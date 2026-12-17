-- +goose Up
-- Keep the catalogue relation, and separately bind the actual resolved Stock.
-- No existing reservation, payment, address, or stock identity is reassigned.
ALTER TABLE inventory.stock
    ADD COLUMN catalog_stock_id uuid GENERATED ALWAYS AS (coalesce(parent_stock_id,id)) STORED,
    ADD UNIQUE (id,catalog_stock_id);
ALTER TABLE commerce.order_items ADD COLUMN catalog_stock_id uuid;
UPDATE commerce.order_items SET catalog_stock_id=stock_id;
ALTER TABLE commerce.order_items
    ALTER COLUMN catalog_stock_id SET NOT NULL,
    DROP CONSTRAINT order_item_stock_snapshot,
    ADD FOREIGN KEY (item_id,catalog_stock_id) REFERENCES catalog.store_items(id,stock_id),
    ADD FOREIGN KEY (stock_id,catalog_stock_id) REFERENCES inventory.stock(id,catalog_stock_id);

-- +goose StatementBegin
CREATE FUNCTION commerce.create_order_on_stock(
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
    JOIN catalog.products p ON p.id = v.product_id AND p.store_id = v.store_id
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

REVOKE ALL ON FUNCTION commerce.create_order_on_stock(uuid,bigint,uuid,bigint[],integer[],text,bigint,text,text,uuid) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.create_order(
    subject uuid,
    target_store bigint,
    request_key uuid,
    item_ids bigint[],
    quantities integer[],
    req_handover_method text DEFAULT NULL,
    req_service_area_id bigint DEFAULT NULL,
    req_delivery_address text DEFAULT NULL,
    req_recipient_name text DEFAULT NULL
)
RETURNS bigint LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT commerce.create_order_on_stock(subject,target_store,request_key,item_ids,quantities,
        req_handover_method,req_service_area_id,req_delivery_address,req_recipient_name,NULL);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.create_order_with_pickup(
    subject uuid,target_store bigint,request_key uuid,item_ids bigint[],quantities integer[],
    handover_method text,service_area_id bigint,delivery_address text,recipient_name text,
    requested_source text, pickup_branch uuid, pickup_revision bigint
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE existing_order bigint; result bigint; pickup jsonb;
BEGIN
    IF (pickup_branch IS NULL) <> (pickup_revision IS NULL)
       OR (pickup_branch IS NOT NULL AND (handover_method IS DISTINCT FROM 'pickup' OR pickup_revision<1)) THEN RETURN -2; END IF;
    PERFORM 1 FROM identity.identity_links l JOIN identity.people p ON p.id=l.person_id
    WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RETURN -4; END IF;
    existing_order := commerce.customer_order_request(subject,request_key);
    IF existing_order>0 THEN
        SELECT location INTO pickup FROM commerce.order_pickup_locations WHERE order_id=existing_order;
        IF (pickup->>'branchId') IS DISTINCT FROM pickup_branch::text
           OR (pickup->>'revision') IS DISTINCT FROM pickup_revision::text THEN RETURN -1; END IF;
    ELSIF pickup_branch IS NOT NULL THEN
        -- Pin the reviewed physical destination until its own Stock is reserved.
        PERFORM 1 FROM merchants.store_branches b
        JOIN geography.service_areas sa ON sa.id=b.service_area_id AND sa.active
        JOIN geography.cities c ON c.id=sa.city_id AND c.active
        WHERE b.store_id=target_store AND b.id=pickup_branch AND b.enabled AND b.pickup_public
          AND b.revision=pickup_revision FOR SHARE OF b,sa,c;
        IF NOT FOUND THEN RETURN -1; END IF;
        SELECT location INTO pickup FROM merchants.available_pickup_branches
        WHERE store_id=target_store AND id=pickup_branch;
        IF NOT FOUND THEN RETURN -1; END IF;
    END IF;
    IF pickup_branch IS NOT NULL THEN
        IF requested_source IS NOT NULL THEN RETURN -2; END IF;
        result := commerce.create_order_on_stock(subject,target_store,request_key,item_ids,quantities,
            handover_method,service_area_id,delivery_address,recipient_name,pickup_branch);
    ELSE
        result := commerce.create_order_with_delivery_source(subject,target_store,request_key,item_ids,quantities,
            handover_method,service_area_id,delivery_address,recipient_name,requested_source);
    END IF;
    IF result>0 AND existing_order<=0 AND pickup IS NOT NULL THEN
        INSERT INTO commerce.order_pickup_locations(order_id,location) VALUES(result,pickup);
    END IF;
    RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.finish_order_stock(target_order bigint,disposition text)
RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
    -- Parent locks serialize releases with the same transfers and reservations.
    PERFORM s.id FROM inventory.stock s
    WHERE s.id IN (SELECT oi.catalog_stock_id FROM commerce.order_items oi WHERE oi.order_id=target_order)
    ORDER BY s.id FOR UPDATE OF s;
    PERFORM s.id FROM inventory.stock s
    WHERE s.id IN (SELECT oi.stock_id FROM commerce.order_items oi WHERE oi.order_id=target_order)
    ORDER BY s.id FOR UPDATE OF s;
    PERFORM inventory.finish_reservation(target_order,d.stock_id,disposition)
    FROM (SELECT DISTINCT stock_id FROM commerce.order_items WHERE order_id=target_order) d
    ORDER BY d.stock_id;
    IF disposition='released' THEN
        PERFORM catalog.bump_stock_offer_revisions(d.stock_id)
        FROM (SELECT DISTINCT catalog_stock_id AS stock_id FROM commerce.order_items WHERE order_id=target_order) d
        ORDER BY d.stock_id;
    END IF;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.public_catalogue_with_pickup(target bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT coalesce(jsonb_agg(jsonb_build_object('id',i.id,'storeId',i.store_id,'title',p.title,
        'unit',i.unit,'priceMinor',i.price_minor,'currency',i.currency,
        'stockQty',greatest(s.available_qty,b.max_qty),'centralStockQty',s.available_qty,
        'pickupStock',coalesce(b.balances,'[]'::jsonb)) ORDER BY i.id),'[]'::jsonb)
    FROM merchants.published_stores store
    JOIN catalog.store_items i ON i.store_id=store.id AND i.available
    JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
    JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
    JOIN catalog.products p ON p.id=v.product_id AND p.store_id=v.store_id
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
REVOKE ALL ON FUNCTION catalog.public_catalogue_with_pickup(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION catalog.public_catalogue_with_pickup(bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION inventory.owner_stock_locations(subject uuid,target_store bigint,target_offer bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT jsonb_build_object('storeId',o.store_id,'itemId',o.id,'stockId',s.id,'unit',s.unit,
      'availableQty',s.available_qty,'revision',o.revision::text,
      'branches',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',b.id,'name',b.name,'enabled',b.enabled,
            'availableQty',coalesce(bs.available_qty,0),
            'heldQty',(SELECT coalesce(sum(r.quantity::numeric),0)::text FROM inventory.reservations r
                       WHERE r.stock_id=bs.id AND r.state='held')) ORDER BY b.name,b.id),'[]'::jsonb)
          FROM merchants.store_branches b
          LEFT JOIN inventory.stock bs ON bs.parent_stock_id=s.id AND bs.branch_id=b.id
          WHERE b.store_id=o.store_id),
      'lastTransfer',(SELECT t.receipt FROM inventory.branch_transfers t WHERE t.stock_id=s.id
               ORDER BY t.sequence_id DESC LIMIT 1))
    FROM catalog.owner_items o
    JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
    JOIN inventory.stock s ON s.id=i.stock_id
    WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id=target_offer;
$$;
-- +goose StatementEnd
