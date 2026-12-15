-- +goose Up
-- Available stock remains the single balance authority. Reservations record
-- outstanding order obligations; movements record effects, not a second balance.
-- Legacy order snapshots establish known current obligations, not invented
-- historical physical counts, movement times or receipts.
CREATE TABLE inventory.reservations (
    order_id bigint NOT NULL REFERENCES commerce.orders(id),
    stock_id uuid NOT NULL REFERENCES inventory.stock(id),
    unit text NOT NULL CHECK (char_length(unit) BETWEEN 1 AND 40),
    quantity integer NOT NULL CHECK (quantity > 0),
    state text NOT NULL CHECK (state IN ('held','released','consumed')),
    origin text NOT NULL CHECK (origin IN ('legacy_snapshot','native')),
    recorded_at timestamptz NOT NULL DEFAULT now(),
    resolved_at timestamptz,
    PRIMARY KEY (order_id,stock_id),
    CHECK (state <> 'held' OR resolved_at IS NULL),
    CHECK (origin <> 'native' OR state='held' OR resolved_at IS NOT NULL)
);
CREATE INDEX inventory_reservation_held_stock_idx ON inventory.reservations(stock_id) WHERE state='held';

-- Preserve unresolved units rather than guessing a conversion.
-- +goose StatementBegin
DO $$
BEGIN
    IF EXISTS (
        SELECT FROM commerce.order_items oi GROUP BY oi.order_id,oi.stock_id
        HAVING count(DISTINCT oi.unit)<>1
    ) OR EXISTS (
        SELECT FROM commerce.order_items oi
        JOIN commerce.orders o ON o.id=oi.order_id
        JOIN inventory.stock s ON s.id=oi.stock_id
        WHERE o.status IN ('pending','accepted','ready') AND oi.unit<>s.unit
    ) THEN
        RAISE EXCEPTION 'Existing stock obligations require explicit unit reconciliation before migration';
    END IF;
END;
$$;
-- +goose StatementEnd
INSERT INTO inventory.reservations (order_id,stock_id,unit,quantity,state,origin)
SELECT oi.order_id,oi.stock_id,min(oi.unit),sum(oi.quantity)::integer,
       CASE WHEN o.status IN ('pending','accepted','ready') THEN 'held'
            WHEN o.status IN ('cancelled','rejected') THEN 'released'
            WHEN o.status='completed' THEN 'consumed' END,
       'legacy_snapshot'
FROM commerce.order_items oi JOIN commerce.orders o ON o.id=oi.order_id
GROUP BY oi.order_id,oi.stock_id,o.status;

CREATE TABLE inventory.movements (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    stock_id uuid NOT NULL REFERENCES inventory.stock(id),
    order_id bigint,
    kind text NOT NULL CHECK (kind IN ('opening','recount','unit_recount','reserve','release','consume')),
    origin text NOT NULL CHECK (origin IN ('legacy_baseline','native')),
    previous_unit text,
    unit text NOT NULL CHECK (char_length(unit) BETWEEN 1 AND 40),
    available_before integer CHECK (available_before >= 0),
    available_after integer NOT NULL CHECK (available_after >= 0),
    quantity integer CHECK (quantity > 0),
    recorded_at timestamptz NOT NULL DEFAULT now(),
    FOREIGN KEY (order_id,stock_id) REFERENCES inventory.reservations(order_id,stock_id),
    CHECK ((kind='opening')=(available_before IS NULL)),
    CHECK ((kind='opening')=(previous_unit IS NULL)),
    CHECK ((kind IN ('reserve','release','consume'))=(order_id IS NOT NULL)),
    CHECK ((order_id IS NULL)=(quantity IS NULL)),
    CHECK (origin<>'legacy_baseline' OR kind='opening'),
    CHECK (kind='opening' OR kind='unit_recount' OR previous_unit=unit),
    CHECK (kind<>'unit_recount' OR previous_unit<>unit),
    CHECK (kind<>'reserve' OR available_before::bigint-available_after=quantity),
    CHECK (kind<>'release' OR available_after::bigint-available_before=quantity),
    CHECK (kind<>'consume' OR available_after=available_before)
);
CREATE UNIQUE INDEX inventory_one_opening ON inventory.movements(stock_id) WHERE kind='opening';
CREATE UNIQUE INDEX inventory_one_order_effect ON inventory.movements(order_id,stock_id,kind) WHERE order_id IS NOT NULL;
CREATE INDEX inventory_movements_stock_idx ON inventory.movements(stock_id,id);
INSERT INTO inventory.movements (stock_id,kind,origin,unit,available_after)
SELECT id,'opening','legacy_baseline',unit,available_qty FROM inventory.stock;

-- The existing owner command now records its initial available quantity.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION inventory.initialize_available(target_sku uuid, stock_unit text, quantity integer)
RETURNS uuid LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE new_stock uuid;
BEGIN
    INSERT INTO inventory.stock (sku_id,unit,available_qty)
    VALUES (target_sku,stock_unit,quantity) RETURNING id INTO new_stock;
    INSERT INTO inventory.movements (stock_id,kind,origin,unit,available_after)
    VALUES (new_stock,'opening','native',stock_unit,quantity);
    RETURN new_stock;
END;
$$;
-- +goose StatementEnd

-- An authorized legacy edit specifies a new available count. Relabeling
-- an active obligation is rejected; a new unit count is explicitly recorded
-- without treating the old and new counts as arithmetically convertible.
-- +goose StatementBegin
CREATE FUNCTION inventory.recount_available(target_stock uuid, stock_unit text, new_quantity integer)
RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE old_stock inventory.stock%ROWTYPE;
BEGIN
    SELECT * INTO STRICT old_stock FROM inventory.stock WHERE id=target_stock FOR UPDATE;
    IF old_stock.unit<>stock_unit AND EXISTS (
        SELECT FROM inventory.reservations WHERE stock_id=target_stock AND state='held'
    ) THEN RAISE EXCEPTION 'Cannot relabel held stock'; END IF;
    IF old_stock.unit=stock_unit AND old_stock.available_qty=new_quantity THEN RETURN; END IF;
    UPDATE inventory.stock SET unit=stock_unit,available_qty=new_quantity WHERE id=target_stock;
    INSERT INTO inventory.movements
       (stock_id,kind,origin,previous_unit,unit,available_before,available_after)
    VALUES (target_stock,CASE WHEN old_stock.unit=stock_unit THEN 'recount' ELSE 'unit_recount' END,
            'native',old_stock.unit,stock_unit,old_stock.available_qty,new_quantity);
END;
$$;
-- +goose StatementEnd

-- One exact aggregate obligation per order and stock. All effects join the
-- Commerce transaction; failed order terms or lost replies cannot duplicate it.
-- +goose StatementBegin
CREATE FUNCTION inventory.reserve(target_order bigint,target_stock uuid,stock_unit text,demand integer)
RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE old_stock inventory.stock%ROWTYPE;
BEGIN
    SELECT * INTO STRICT old_stock FROM inventory.stock WHERE id=target_stock FOR UPDATE;
    IF demand<=0 OR old_stock.unit<>stock_unit OR old_stock.available_qty<demand
    THEN RAISE EXCEPTION 'Invalid stock reservation'; END IF;
    INSERT INTO inventory.reservations(order_id,stock_id,unit,quantity,state,origin)
    VALUES(target_order,target_stock,stock_unit,demand,'held','native');
    UPDATE inventory.stock SET available_qty=available_qty-demand WHERE id=target_stock;
    INSERT INTO inventory.movements
        (stock_id,order_id,kind,origin,previous_unit,unit,available_before,available_after,quantity)
    VALUES(target_stock,target_order,'reserve','native',stock_unit,stock_unit,
           old_stock.available_qty,old_stock.available_qty-demand,demand);
END;
$$;
-- +goose StatementEnd

-- A held reservation becomes released OR consumed exactly once. Consumption
-- does not debit availability again; the debit occurred at reservation.
-- +goose StatementBegin
CREATE FUNCTION inventory.finish_reservation(target_order bigint,target_stock uuid,disposition text)
RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE old_stock inventory.stock%ROWTYPE;
        held inventory.reservations%ROWTYPE;
        resulting integer;
BEGIN
    IF disposition NOT IN ('released','consumed') THEN RAISE EXCEPTION 'Invalid reservation disposition'; END IF;
    SELECT * INTO STRICT old_stock FROM inventory.stock WHERE id=target_stock FOR UPDATE;
    SELECT * INTO STRICT held FROM inventory.reservations
    WHERE order_id=target_order AND stock_id=target_stock FOR UPDATE;
    IF held.state<>'held' OR held.unit<>old_stock.unit
    THEN RAISE EXCEPTION 'Reservation cannot be resolved'; END IF;
    resulting:=old_stock.available_qty;
    IF disposition='released' THEN
        resulting:=resulting+held.quantity;
        UPDATE inventory.stock SET available_qty=resulting WHERE id=target_stock;
    END IF;
    UPDATE inventory.reservations SET state=disposition,resolved_at=now()
    WHERE order_id=target_order AND stock_id=target_stock;
    INSERT INTO inventory.movements
        (stock_id,order_id,kind,origin,previous_unit,unit,available_before,available_after,quantity)
    VALUES(target_stock,target_order,CASE WHEN disposition='released' THEN 'release' ELSE 'consume' END,
           'native',held.unit,held.unit,old_stock.available_qty,resulting,held.quantity);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.recount_available(uuid,text,integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION inventory.reserve(bigint,uuid,text,integer) FROM PUBLIC;
REVOKE ALL ON FUNCTION inventory.finish_reservation(bigint,uuid,text) FROM PUBLIC;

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
           OR EXISTS (SELECT FROM inventory.reservations WHERE stock_id=current_item.stock_id AND state='held')
        THEN RETURN -1; END IF;
    END IF;
    UPDATE catalog.store_items
    SET unit = item_unit,
        price_minor = item_price,
        currency = item_currency,
        available = item_available
    WHERE id = target_item;
    PERFORM catalog.rename_private_product(current_item.sku_id, target_store, item_title);
    PERFORM inventory.recount_available(current_item.stock_id, item_unit, item_stock);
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

    PERFORM inventory.reserve(result,d.stock_id,d.unit,d.quantity)
    FROM (SELECT stock_id,min(unit) AS unit,sum(quantity)::integer AS quantity
          FROM commerce.order_items WHERE order_id=result GROUP BY stock_id) d
    ORDER BY d.stock_id;
    PERFORM catalog.bump_stock_offer_revisions(d.stock_id)
    FROM (SELECT DISTINCT stock_id FROM commerce.order_items WHERE order_id=result) d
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

-- +goose StatementBegin
CREATE FUNCTION commerce.finish_order_stock(target_order bigint,disposition text)
RETURNS void LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
    PERFORM s.id FROM inventory.stock s
    WHERE s.id IN (SELECT oi.stock_id FROM commerce.order_items oi WHERE oi.order_id=target_order)
    ORDER BY s.id FOR UPDATE OF s;
    PERFORM inventory.finish_reservation(target_order,d.stock_id,disposition)
    FROM (SELECT DISTINCT stock_id FROM commerce.order_items WHERE order_id=target_order) d
    ORDER BY d.stock_id;
    IF disposition='released' THEN
        PERFORM catalog.bump_stock_offer_revisions(d.stock_id)
        FROM (SELECT DISTINCT stock_id FROM commerce.order_items WHERE order_id=target_order) d
        ORDER BY d.stock_id;
    END IF;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.finish_order_stock(bigint,text) FROM PUBLIC;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.restore_order_stock(target_order bigint)
RETURNS void LANGUAGE sql SET search_path = pg_catalog AS $$
    SELECT commerce.finish_order_stock(target_order,'released');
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
        PERFORM commerce.restore_order_stock(target_order);
    ELSIF action='complete' THEN
        PERFORM commerce.finish_order_stock(target_order,'consumed');
    END IF;

    UPDATE commerce.orders
    SET status = next_status, revision = revision + 1
    WHERE id = target_order;

    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.advance_delivery(target bigint, received boolean)
RETURNS bigint LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE result bigint;
BEGIN
    UPDATE commerce.orders SET revision=revision+1,
        status=CASE WHEN received THEN 'completed' ELSE status END
    WHERE id=target AND status='ready' RETURNING revision INTO result;
    IF received AND result IS NOT NULL THEN
        PERFORM commerce.finish_order_stock(target,'consumed');
    END IF;
    RETURN result;
END;
$$;
-- +goose StatementEnd

DROP FUNCTION inventory.set_available(uuid,integer);
DROP FUNCTION inventory.adjust_available(uuid,integer);
