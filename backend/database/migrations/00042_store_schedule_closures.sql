-- +goose Up
-- Merchant-authored closures use the same local calendar as weekly hours.
CREATE TABLE merchants.store_schedule_closures (
    store_id bigint NOT NULL REFERENCES merchants.store_availability(store_id) ON DELETE CASCADE,
    local_date date NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (store_id, local_date)
);
REVOKE ALL ON merchants.store_schedule_closures FROM PUBLIC, scope_runtime;

-- The API accepts canonical YYYY-MM-DD dates only, with bounded and unique entries.
-- +goose StatementBegin
CREATE FUNCTION merchants.valid_schedule_closure_dates(target jsonb)
RETURNS boolean LANGUAGE plpgsql IMMUTABLE SET search_path = pg_catalog AS $$
DECLARE
    entry jsonb;
    text_date text;
    parsed_date date;
    item_count integer;
BEGIN
    IF target IS NULL OR jsonb_typeof(target) IS DISTINCT FROM 'array' THEN RETURN false; END IF;
    item_count := jsonb_array_length(target);
    IF item_count > 366 THEN RETURN false; END IF;
    FOR entry IN SELECT value FROM jsonb_array_elements(target)
    LOOP
        IF jsonb_typeof(entry) IS DISTINCT FROM 'string' THEN RETURN false; END IF;
        text_date := entry #>> '{}';
        IF text_date !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN RETURN false; END IF;
        parsed_date := text_date::date;
        IF parsed_date::text <> text_date THEN RETURN false; END IF;
    END LOOP;
    RETURN (SELECT count(DISTINCT value) = item_count FROM jsonb_array_elements_text(target) AS dates(value));
EXCEPTION WHEN OTHERS THEN
    RETURN false;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.valid_schedule_closure_dates(jsonb) FROM PUBLIC;

-- A saved closure overrides the weekly schedule for that Aden calendar date.
-- Disabled weekly schedules ignore saved closures, and accepted orders/replays
-- are resolved before this function is consulted by checkout.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.store_schedule_open(target bigint, instant timestamptz)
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
    IF EXISTS (
        SELECT 1 FROM merchants.store_schedule_closures c
        WHERE c.store_id = target AND c.local_date = local_clock::date
    ) THEN RETURN false; END IF;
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
REVOKE ALL ON FUNCTION merchants.store_schedule_open(bigint,timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION merchants.store_schedule_open(bigint,timestamptz) TO scope_runtime;

CREATE OR REPLACE VIEW merchants.owner_availability AS
    SELECT l.provider_subject, a.store_id, a.accepting_orders, a.pause_reason, a.revision,
           a.pickup_enabled, a.delivery_enabled, a.schedule_enabled,
           CASE WHEN a.schedule_enabled THEN merchants.store_schedule_open(a.store_id, now()) ELSE true END AS open_now,
           'Asia/Aden'::text AS time_zone, a.weekly_hours,
           COALESCE((SELECT jsonb_agg(to_char(c.local_date, 'YYYY-MM-DD') ORDER BY c.local_date)
                     FROM merchants.store_schedule_closures c WHERE c.store_id = a.store_id), '[]'::jsonb) AS closed_dates
    FROM merchants.store_availability a
    JOIN merchants.store_owners o ON o.store_id = a.store_id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id
    JOIN identity.store_access_grants g ON g.store_id = a.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL;

DROP FUNCTION merchants.set_store_availability(uuid,bigint,bigint,boolean,text,boolean,boolean,boolean,jsonb);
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
    next_weekly_hours jsonb DEFAULT NULL,
    next_closed_dates jsonb DEFAULT NULL
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    current_row merchants.store_availability%ROWTYPE;
BEGIN
    IF expected IS NULL OR expected < 1 OR accepting IS NULL OR reason IS NULL OR
       ((next_schedule_enabled IS NULL) <> (next_weekly_hours IS NULL)) OR
       (next_weekly_hours IS NOT NULL AND NOT merchants.valid_weekly_hours(next_weekly_hours)) OR
       (next_closed_dates IS NOT NULL AND NOT merchants.valid_schedule_closure_dates(next_closed_dates)) OR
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

    IF current_row.revision <> expected THEN RETURN -1; END IF;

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

    IF next_closed_dates IS NOT NULL THEN
        DELETE FROM merchants.store_schedule_closures WHERE store_id = target;
        INSERT INTO merchants.store_schedule_closures(store_id, local_date)
        SELECT target, value::date FROM jsonb_array_elements_text(next_closed_dates) AS dates(value)
        ORDER BY value::date;
    END IF;

    RETURN current_row.revision + 1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.set_store_availability(uuid,bigint,bigint,boolean,text,boolean,boolean,boolean,jsonb,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION merchants.set_store_availability(uuid,bigint,bigint,boolean,text,boolean,boolean,boolean,jsonb,jsonb) TO scope_runtime;
