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
CREATE FUNCTION geography.set_city_operating_hours(subject uuid, target_city bigint, enabled boolean, hours jsonb, expected bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    current_row geography.city_operating_hours%ROWTYPE;
BEGIN
    IF target_city IS NULL OR target_city < 1 OR enabled IS NULL OR
       NOT merchants.valid_weekly_hours(hours) OR (expected IS NOT NULL AND expected < 1)
    THEN RETURN -1; END IF;

    SELECT l.person_id INTO actor FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
    WHERE l.provider_subject=subject FOR SHARE OF l,o;
    IF NOT FOUND THEN RETURN -2; END IF;

    -- Serialize creation and updates with city changes and other schedule writers.
    PERFORM 1 FROM geography.cities WHERE id=target_city AND active FOR UPDATE;
    IF NOT FOUND THEN RETURN 0; END IF;
    SELECT * INTO current_row FROM geography.city_operating_hours WHERE city_id=target_city FOR UPDATE;
    IF NOT FOUND THEN
        IF expected IS NOT NULL AND expected <> 1 THEN RETURN -4; END IF;
        -- The public view exposes an unconfigured schedule at revision 1.
        IF NOT enabled AND hours='[[], [], [], [], [], [], []]'::jsonb THEN RETURN 1; END IF;
        INSERT INTO geography.city_operating_hours(city_id,schedule_enabled,weekly_hours,revision,updated_by_subject)
        VALUES (target_city,enabled,hours,2,subject);
        RETURN 2;
    END IF;

    IF (current_row.schedule_enabled,current_row.weekly_hours)=(enabled,hours) AND
       (expected IS NULL OR expected=current_row.revision OR expected=current_row.revision-1)
    THEN RETURN current_row.revision; END IF;
    IF expected IS NULL OR expected<>current_row.revision OR current_row.revision=9223372036854775807
    THEN RETURN -4; END IF;

    UPDATE geography.city_operating_hours
    SET schedule_enabled=enabled,weekly_hours=hours,revision=revision+1,
        updated_at=clock_timestamp(),updated_by_subject=subject
    WHERE city_id=target_city;
    RETURN current_row.revision+1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION geography.set_city_operating_hours(subject uuid, target_city bigint, enabled boolean, hours jsonb, expected bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION geography.set_city_operating_hours(subject uuid, target_city bigint, enabled boolean, hours jsonb, expected bigint) TO scope_runtime;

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
