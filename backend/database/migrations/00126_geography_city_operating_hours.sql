-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION geography.city_platform_open(target_city_id bigint, instant timestamp with time zone) RETURNS boolean
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    enabled boolean;
    schedule jsonb;
    local_clock timestamp without time zone;
    weekday integer;
    prior_weekday integer;
    minute_of_day integer;
    period_json jsonb;
    opens integer;
    closes integer;
BEGIN
    SELECT h.schedule_enabled, h.weekly_hours INTO enabled, schedule
    FROM geography.city_operating_hours h
    WHERE h.city_id = target_city_id;
    IF NOT FOUND OR NOT enabled THEN RETURN true; END IF;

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
REVOKE ALL ON FUNCTION geography.city_platform_open(target_city_id bigint, instant timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION geography.city_platform_open(target_city_id bigint, instant timestamp with time zone) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION geography.store_allowed_for_city_hours(target_store bigint, target_city_id bigint, handover_method text, instant timestamp with time zone) RETURNS boolean
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    policy text;
BEGIN
    IF target_city_id IS NULL OR geography.city_platform_open(target_city_id, instant) THEN
        RETURN true;
    END IF;
    SELECT a.outside_platform_hours_policy INTO policy
    FROM merchants.store_availability a
    WHERE a.store_id = target_store;
    IF NOT FOUND THEN
        RETURN handover_method = 'pickup';
    END IF;
    IF policy = 'all_orders' THEN
        RETURN false;
    END IF;
    RETURN handover_method = 'pickup';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION geography.store_allowed_for_city_hours(target_store bigint, target_city_id bigint, handover_method text, instant timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION geography.store_allowed_for_city_hours(target_store bigint, target_city_id bigint, handover_method text, instant timestamp with time zone) TO scope_runtime;

CREATE VIEW geography.public_city_operating_hours AS
 SELECT c.id AS city_id,
    c.country_code,
    c.name AS city_name,
    COALESCE(h.schedule_enabled, false) AS schedule_enabled,
    geography.city_platform_open(c.id, now()) AS open_now,
    COALESCE(h.weekly_hours, '[[], [], [], [], [], [], []]'::jsonb) AS weekly_hours,
    COALESCE(h.revision, (1)::bigint) AS revision
   FROM (geography.cities c
     LEFT JOIN geography.city_operating_hours h ON ((h.city_id = c.id)))
  WHERE (c.active = true);
GRANT SELECT ON TABLE geography.public_city_operating_hours TO scope_runtime;
