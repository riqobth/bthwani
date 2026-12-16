-- +goose Up
-- Merchant-owned weekly Store hours use Yemen's explicit Asia/Aden local time.
-- Empty days remain closed. Hours are never inferred from Store location text.
-- +goose StatementBegin
CREATE FUNCTION merchants.valid_weekly_hours(target jsonb)
RETURNS boolean LANGUAGE plpgsql IMMUTABLE SET search_path = pg_catalog AS $$
DECLARE
    day_json jsonb;
    period_json jsonb;
    open_text text;
    close_text text;
    open_minute integer;
    close_minute integer;
    weekday integer;
    object_fields integer;
BEGIN
    IF target IS NULL OR jsonb_typeof(target) IS DISTINCT FROM 'array' THEN RETURN false; END IF;
    IF jsonb_array_length(target) <> 7 THEN RETURN false; END IF;
    FOR weekday IN 0..6 LOOP
        day_json := target -> weekday;
        IF jsonb_typeof(day_json) IS DISTINCT FROM 'array' THEN
            RETURN false;
        END IF;
        IF jsonb_array_length(day_json) > 8 THEN RETURN false; END IF;
        FOR period_json IN SELECT value FROM jsonb_array_elements(day_json)
        LOOP
            IF jsonb_typeof(period_json) IS DISTINCT FROM 'object' THEN RETURN false; END IF;
            SELECT count(*) INTO object_fields FROM jsonb_object_keys(period_json);
            IF period_json - 'opensAt' - 'closesAt' <> '{}'::jsonb OR object_fields <> 2 OR
               jsonb_typeof(period_json -> 'opensAt') IS DISTINCT FROM 'string' OR
               jsonb_typeof(period_json -> 'closesAt') IS DISTINCT FROM 'string' THEN
                RETURN false;
            END IF;
            open_text := period_json ->> 'opensAt';
            close_text := period_json ->> 'closesAt';
            IF open_text !~ '^(?:[01][0-9]|2[0-3]):[0-5][0-9]$' OR
               close_text !~ '^(?:[01][0-9]|2[0-3]):[0-5][0-9]$|^24:00$' THEN
                RETURN false;
            END IF;
            open_minute := split_part(open_text, ':', 1)::integer * 60 + split_part(open_text, ':', 2)::integer;
            close_minute := split_part(close_text, ':', 1)::integer * 60 + split_part(close_text, ':', 2)::integer;
            IF close_text = '24:00' THEN close_minute := 1440; END IF;
            IF open_minute = close_minute THEN RETURN false; END IF;
        END LOOP;
    END LOOP;

    RETURN NOT EXISTS (
        WITH intervals AS (
            SELECT dow::integer,
                   period.ordinality::integer AS period_no,
                   split_part(period.value ->> 'opensAt', ':', 1)::integer * 60 +
                       split_part(period.value ->> 'opensAt', ':', 2)::integer AS opens,
                   CASE WHEN period.value ->> 'closesAt' = '24:00' THEN 1440 ELSE
                       split_part(period.value ->> 'closesAt', ':', 1)::integer * 60 +
                       split_part(period.value ->> 'closesAt', ':', 2)::integer END AS closes
            FROM generate_series(0, 6) AS days(dow)
            CROSS JOIN LATERAL jsonb_array_elements(target -> days.dow)
                WITH ORDINALITY AS period(value, ordinality)
        ), segments AS (
            SELECT dow, dow * 10 + period_no AS period_id, opens AS starts, CASE WHEN opens > closes THEN 1440 ELSE closes END AS ends
            FROM intervals
            WHERE opens < closes OR opens > closes
            UNION ALL
            SELECT (dow + 1) % 7, dow * 10 + period_no, 0, closes
            FROM intervals
            WHERE opens > closes AND closes > 0
        )
        SELECT 1 FROM segments a JOIN segments b USING (dow)
        WHERE a.period_id < b.period_id AND a.starts < b.ends AND b.starts < a.ends
    );
END;
$$;
-- +goose StatementEnd

ALTER TABLE merchants.store_availability
    ADD COLUMN schedule_enabled boolean NOT NULL DEFAULT false,
    ADD COLUMN weekly_hours jsonb NOT NULL DEFAULT '[[],[],[],[],[],[],[]]'::jsonb,
    ADD CONSTRAINT store_availability_weekly_hours_check CHECK (merchants.valid_weekly_hours(weekly_hours));

-- A disabled schedule preserves current behavior. Enabled hours gate only new
-- Store orders. Retries and already accepted fulfillment are unaffected.
-- +goose StatementBegin
CREATE FUNCTION merchants.store_schedule_open(target bigint, instant timestamptz)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    schedule_enabled boolean;
    schedule jsonb;
    local_clock timestamp without time zone;
    weekday integer;
    prior_weekday integer;
    minute_of_day integer;
    period_json jsonb;
    opens integer;
    closes integer;
BEGIN
    SELECT a.schedule_enabled, a.weekly_hours INTO schedule_enabled, schedule
    FROM merchants.store_availability a
    JOIN merchants.store_drafts d ON d.store_id = a.store_id AND d.stage = 'published'
    WHERE a.store_id = target;
    IF NOT FOUND THEN RETURN false; END IF;
    IF NOT schedule_enabled THEN RETURN true; END IF;
    local_clock := instant AT TIME ZONE 'Asia/Aden';
    weekday := extract(dow FROM local_clock)::integer;
    prior_weekday := (weekday + 6) % 7;
    minute_of_day := extract(hour FROM local_clock)::integer * 60 + extract(minute FROM local_clock)::integer;

    FOR period_json IN SELECT value FROM jsonb_array_elements(schedule -> weekday)
    LOOP
        opens := split_part(period_json ->> 'opensAt', ':', 1)::integer * 60 + split_part(period_json ->> 'opensAt', ':', 2)::integer;
        closes := CASE WHEN period_json ->> 'closesAt' = '24:00' THEN 1440 ELSE
            split_part(period_json ->> 'closesAt', ':', 1)::integer * 60 + split_part(period_json ->> 'closesAt', ':', 2)::integer END;
        IF (opens < closes AND minute_of_day >= opens AND minute_of_day < closes) OR
           (opens > closes AND minute_of_day >= opens) THEN RETURN true; END IF;
    END LOOP;
    FOR period_json IN SELECT value FROM jsonb_array_elements(schedule -> prior_weekday)
    LOOP
        opens := split_part(period_json ->> 'opensAt', ':', 1)::integer * 60 + split_part(period_json ->> 'opensAt', ':', 2)::integer;
        closes := CASE WHEN period_json ->> 'closesAt' = '24:00' THEN 1440 ELSE
            split_part(period_json ->> 'closesAt', ':', 1)::integer * 60 + split_part(period_json ->> 'closesAt', ':', 2)::integer END;
        IF opens > closes AND minute_of_day < closes THEN RETURN true; END IF;
    END LOOP;
    RETURN false;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.valid_weekly_hours(jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION merchants.store_schedule_open(bigint,timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION merchants.store_schedule_open(bigint,timestamptz) TO scope_runtime;

CREATE OR REPLACE VIEW merchants.owner_availability AS
    SELECT l.provider_subject, a.store_id, a.accepting_orders, a.pause_reason, a.revision,
           a.pickup_enabled, a.delivery_enabled, a.schedule_enabled,
           CASE WHEN a.schedule_enabled THEN merchants.store_schedule_open(a.store_id, now()) ELSE true END AS open_now,
           'Asia/Aden'::text AS time_zone, a.weekly_hours
    FROM merchants.store_availability a
    JOIN merchants.store_owners o ON o.store_id = a.store_id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id
    JOIN identity.store_access_grants g ON g.store_id = a.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL;

CREATE OR REPLACE VIEW merchants.published_stores AS
    SELECT s.id, s.name, d.city, d.address, d.activity, a.accepting_orders, a.pause_reason,
           a.pickup_enabled, a.delivery_enabled, a.schedule_enabled,
           merchants.store_schedule_open(a.store_id, now()) AS open_now,
           'Asia/Aden'::text AS time_zone, a.weekly_hours
    FROM merchants.store_drafts d
    JOIN merchants.stores s ON s.id = d.store_id
    JOIN merchants.store_owners o ON o.store_id = s.id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    JOIN merchants.store_availability a ON a.store_id = s.id
    WHERE d.stage = 'published';

DROP FUNCTION merchants.set_store_availability(uuid,bigint,bigint,boolean,text,boolean,boolean);
-- +goose StatementBegin
CREATE FUNCTION merchants.set_store_availability(
    subject uuid,
    target bigint,
    expected bigint,
    accepting boolean,
    reason text,
    pickup boolean,
    delivery boolean,
    next_schedule_enabled boolean DEFAULT NULL,
    next_weekly_hours jsonb DEFAULT NULL
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    current_row merchants.store_availability%ROWTYPE;
BEGIN
    IF expected IS NULL OR expected < 1 OR accepting IS NULL OR reason IS NULL OR
       ((next_schedule_enabled IS NULL) <> (next_weekly_hours IS NULL)) OR
       (next_weekly_hours IS NOT NULL AND NOT merchants.valid_weekly_hours(next_weekly_hours)) OR
       pickup IS NULL OR delivery IS NULL OR (NOT pickup AND NOT delivery) OR
       char_length(reason) > 200 OR btrim(reason) <> reason OR (accepting AND reason <> '') THEN
        RETURN -3;
    END IF;

    PERFORM 1
    FROM identity.identity_links l
    JOIN merchants.merchants m ON m.person_id = l.person_id
    WHERE l.provider_subject = subject AND m.state = 'active'
    FOR SHARE OF m, l;
    IF NOT FOUND THEN RETURN -2; END IF;

    SELECT a.* INTO current_row
    FROM merchants.store_availability a
    JOIN merchants.store_owners o ON o.store_id = a.store_id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id
    JOIN identity.store_access_grants g ON g.store_id = a.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
    WHERE l.provider_subject = subject AND a.store_id = target
    FOR UPDATE OF a FOR SHARE OF o, m, l, g;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF current_row.revision <> expected THEN
        RETURN -1;
    END IF;

    UPDATE merchants.store_availability
    SET accepting_orders = accepting,
        pause_reason = reason,
        pickup_enabled = pickup,
        delivery_enabled = delivery,
        schedule_enabled = COALESCE(next_schedule_enabled,current_row.schedule_enabled),
        weekly_hours = COALESCE(next_weekly_hours,current_row.weekly_hours),
        revision = current_row.revision + 1,
        updated_at = now()
    WHERE store_id = target;

    RETURN current_row.revision + 1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.set_store_availability(uuid,bigint,bigint,boolean,text,boolean,boolean,boolean,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION merchants.set_store_availability(uuid,bigint,bigint,boolean,text,boolean,boolean,boolean,jsonb) TO scope_runtime;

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
    store_accepting boolean;
    pickup_ok boolean;
    schedule_is_enabled boolean;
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

    SELECT a.accepting_orders, a.pickup_enabled, a.schedule_enabled INTO store_accepting, pickup_ok, schedule_is_enabled
    FROM merchants.store_drafts d
    JOIN merchants.store_owners so ON so.store_id = d.store_id
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
    JOIN merchants.store_availability a ON a.store_id = d.store_id
    WHERE d.store_id = target_store AND d.stage = 'published'
    FOR SHARE OF d, a, m;
    IF NOT FOUND THEN RETURN 0; END IF;
    IF NOT store_accepting THEN RETURN -6; END IF;
    IF schedule_is_enabled AND NOT merchants.store_schedule_open(target_store, now()) THEN RETURN -6; END IF;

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
       computed_total < 0 OR computed_total > 9007199254740991 THEN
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
    -- A zero total cannot fund a delivery hold. Its only method must
    -- be available at checkout, under the same Store lock as ordering.
    IF computed_total = 0 AND NOT pickup_ok THEN RETURN -6; END IF;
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
REVOKE ALL ON FUNCTION commerce.create_order(uuid,bigint,uuid,bigint[],integer[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION commerce.create_order(uuid,bigint,uuid,bigint[],integer[]) TO scope_runtime;
