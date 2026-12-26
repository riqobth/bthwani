-- +goose Up
-- Per-city platform operating hours use Yemen's explicit Asia/Aden local time
-- and reuse merchants.valid_weekly_hours(jsonb) for canonical validation.
-- Cities with no row or schedule_enabled = false remain open.
CREATE TABLE geography.city_operating_hours (
    city_id bigint PRIMARY KEY REFERENCES geography.cities(id) ON DELETE CASCADE,
    schedule_enabled boolean NOT NULL DEFAULT false,
    weekly_hours jsonb NOT NULL DEFAULT '[[],[],[],[],[],[],[]]'::jsonb,
    revision bigint NOT NULL DEFAULT 1 CHECK (revision >= 1),
    updated_at timestamptz NOT NULL DEFAULT now(),
    updated_by_subject uuid,
    CONSTRAINT city_operating_hours_weekly_hours_check CHECK (merchants.valid_weekly_hours(weekly_hours))
);
REVOKE ALL ON geography.city_operating_hours FROM PUBLIC, scope_runtime;

-- Store-owned policy controlling whether outside city platform hours pauses
-- delivery only (default) or all new orders including store pickup.
ALTER TABLE merchants.store_availability
    ADD COLUMN outside_platform_hours_policy text NOT NULL DEFAULT 'delivery_only'
        CHECK (outside_platform_hours_policy IN ('delivery_only', 'all_orders'));

-- Evaluates whether a city's platform hours are open at the given instant.
-- Absent rows or disabled schedules preserve open behavior.
-- +goose StatementBegin
CREATE FUNCTION geography.city_platform_open(target_city_id bigint, instant timestamptz)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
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
REVOKE ALL ON FUNCTION geography.city_platform_open(bigint, timestamptz) FROM PUBLIC;

-- +goose Down
DROP FUNCTION IF EXISTS geography.city_platform_open(bigint, timestamptz);
ALTER TABLE merchants.store_availability
    DROP COLUMN IF EXISTS outside_platform_hours_policy;
DROP TABLE IF EXISTS geography.city_operating_hours;
