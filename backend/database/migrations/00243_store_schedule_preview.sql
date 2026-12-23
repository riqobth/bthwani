-- +goose Up
-- One schedule evaluator serves saved enforcement and proposed previews.
-- +goose StatementBegin
CREATE FUNCTION merchants.schedule_open_at(schedule_enabled boolean, schedule jsonb, closed_dates date[], instant timestamptz)
RETURNS boolean LANGUAGE plpgsql STABLE SET search_path=pg_catalog AS $$
DECLARE
    local_clock timestamp without time zone;
    weekday integer;
    prior_weekday integer;
    minute_of_day integer;
    period_json jsonb;
    opens integer;
    closes integer;
BEGIN
    IF instant IS NULL OR schedule_enabled IS NULL OR schedule IS NULL OR closed_dates IS NULL THEN RETURN false; END IF;
    IF NOT schedule_enabled THEN RETURN true; END IF;
    local_clock := instant AT TIME ZONE 'Asia/Aden';
    IF local_clock::date = ANY(closed_dates) THEN RETURN false; END IF;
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

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.store_schedule_open(target bigint, instant timestamptz)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT coalesce((
  SELECT merchants.schedule_open_at(a.schedule_enabled,a.weekly_hours,
   ARRAY(SELECT c.local_date FROM merchants.store_schedule_closures c WHERE c.store_id=target),instant)
  FROM merchants.store_availability a
  JOIN merchants.store_drafts d ON d.store_id=a.store_id AND d.stage='published'
  WHERE a.store_id=target
 ),false);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION merchants.preview_store_schedule(subject uuid,target bigint,enabled boolean,hours jsonb,closures jsonb,instant timestamptz)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE saved merchants.owner_availability%ROWTYPE;
BEGIN
 SELECT * INTO saved FROM merchants.owner_availability WHERE provider_subject=subject AND store_id=target;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF enabled IS NULL OR instant IS NULL OR NOT merchants.valid_weekly_hours(hours)
  OR NOT merchants.valid_schedule_closure_dates(closures) THEN RETURN '400'::jsonb; END IF;
 RETURN jsonb_build_object(
  'savedOpen',merchants.schedule_open_at(saved.schedule_enabled,saved.weekly_hours,
    ARRAY(SELECT x::date FROM jsonb_array_elements_text(saved.closed_dates) x),instant),
  'proposedOpen',merchants.schedule_open_at(enabled,hours,
    ARRAY(SELECT x::date FROM jsonb_array_elements_text(closures) x),instant),
  'revision',saved.revision::text);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.schedule_open_at(boolean,jsonb,date[],timestamptz),
 merchants.preview_store_schedule(uuid,bigint,boolean,jsonb,jsonb,timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION merchants.preview_store_schedule(uuid,bigint,boolean,jsonb,jsonb,timestamptz) TO scope_runtime;

-- +goose Down
DROP FUNCTION merchants.preview_store_schedule(uuid,bigint,boolean,jsonb,jsonb,timestamptz);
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
DROP FUNCTION merchants.schedule_open_at(boolean,jsonb,date[],timestamptz);
