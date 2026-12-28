-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION merchants.ensure_store_availability() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    INSERT INTO merchants.store_availability (store_id)
    VALUES (NEW.id)
    ON CONFLICT (store_id) DO NOTHING;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.ensure_store_availability() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION merchants.next_store_opening(target bigint, instant timestamp with time zone) RETURNS timestamp with time zone
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE schedule jsonb; candidate timestamptz;
BEGIN
 SELECT a.weekly_hours INTO schedule
 FROM merchants.store_availability a JOIN merchants.published_stores s ON s.id=a.store_id
 WHERE a.store_id=target AND a.accepting_orders AND a.schedule_enabled;
 IF NOT FOUND OR instant IS NULL OR merchants.store_schedule_open(target,instant) THEN RETURN NULL; END IF;
 IF NOT EXISTS(SELECT FROM jsonb_array_elements(schedule) d WHERE jsonb_array_length(d)>0) THEN RETURN NULL; END IF;
 -- At most 366 saved closure dates plus one weekly cycle. Midnight also
 -- covers an overnight period that resumes after a closure.
 FOR candidate IN
  WITH days AS (
   SELECT (instant AT TIME ZONE 'Asia/Aden')::date+n AS day FROM generate_series(0,373) n
  ), boundaries AS (
   SELECT day::timestamp AS local_time FROM days
   UNION ALL
   SELECT day::timestamp+(p->>'opensAt')::time FROM days
   CROSS JOIN LATERAL jsonb_array_elements(schedule->extract(dow FROM day)::integer) p
  )
  SELECT DISTINCT local_time AT TIME ZONE 'Asia/Aden' FROM boundaries
  WHERE local_time > instant AT TIME ZONE 'Asia/Aden'
  ORDER BY 1
 LOOP
  IF merchants.store_schedule_open(target,candidate) THEN RETURN candidate; END IF;
 END LOOP;
 RETURN NULL;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.next_store_opening(target bigint, instant timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.next_store_opening(target bigint, instant timestamp with time zone) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.preview_store_schedule(subject uuid, target bigint, enabled boolean, hours jsonb, closures jsonb, instant timestamp with time zone) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION merchants.preview_store_schedule(subject uuid, target bigint, enabled boolean, hours jsonb, closures jsonb, instant timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.preview_store_schedule(subject uuid, target bigint, enabled boolean, hours jsonb, closures jsonb, instant timestamp with time zone) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.schedule_open_at(schedule_enabled boolean, schedule jsonb, closed_dates date[], instant timestamp with time zone) RETURNS boolean
    LANGUAGE plpgsql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION merchants.schedule_open_at(schedule_enabled boolean, schedule jsonb, closed_dates date[], instant timestamp with time zone) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION merchants.set_store_availability(subject uuid, target bigint, expected bigint, accepting boolean, reason text, pickup boolean, delivery boolean, next_schedule_enabled boolean DEFAULT NULL::boolean, next_weekly_hours jsonb DEFAULT NULL::jsonb, next_closed_dates jsonb DEFAULT NULL::jsonb, next_service_area_ids bigint[] DEFAULT NULL::bigint[], next_store_delivery_enabled boolean DEFAULT NULL::boolean, next_platform_delivery_enabled boolean DEFAULT NULL::boolean) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    current_row merchants.store_availability%ROWTYPE;
    matched_areas integer;
    effective_store_delivery boolean;
    effective_platform_delivery boolean;
BEGIN
    IF expected IS NULL OR expected < 1 OR accepting IS NULL OR reason IS NULL OR
       ((next_schedule_enabled IS NULL) <> (next_weekly_hours IS NULL)) OR
       (next_weekly_hours IS NOT NULL AND NOT merchants.valid_weekly_hours(next_weekly_hours)) OR
       (next_closed_dates IS NOT NULL AND NOT merchants.valid_schedule_closure_dates(next_closed_dates)) OR
       (next_service_area_ids IS NOT NULL AND NOT merchants.valid_service_area_ids(next_service_area_ids)) OR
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

    effective_store_delivery := COALESCE(next_store_delivery_enabled, current_row.store_delivery_enabled);
    effective_platform_delivery := COALESCE(next_platform_delivery_enabled, current_row.platform_delivery_enabled);
    IF delivery AND NOT effective_store_delivery AND NOT effective_platform_delivery THEN
        RETURN -3;
    END IF;

    IF next_service_area_ids IS NOT NULL THEN
        IF cardinality(next_service_area_ids) > 0 THEN
            PERFORM sa.id
            FROM geography.service_areas sa
            JOIN geography.cities c ON c.id = sa.city_id AND c.active
            WHERE sa.id = ANY(next_service_area_ids) AND sa.active
            ORDER BY sa.id
            FOR SHARE OF sa, c;
            GET DIAGNOSTICS matched_areas = ROW_COUNT;
            IF matched_areas <> cardinality(next_service_area_ids) THEN
                RETURN -4;
            END IF;
        END IF;
        DELETE FROM merchants.store_service_areas WHERE store_id = target;
        INSERT INTO merchants.store_service_areas (store_id, service_area_id)
        SELECT target, area_id FROM unnest(next_service_area_ids) AS area_id
        ORDER BY area_id;
    END IF;

    UPDATE merchants.store_availability
    SET accepting_orders = accepting,
        pause_reason = reason,
        pickup_enabled = pickup,
        delivery_enabled = delivery,
        schedule_enabled = COALESCE(next_schedule_enabled, current_row.schedule_enabled),
        weekly_hours = COALESCE(next_weekly_hours, current_row.weekly_hours),
        store_delivery_enabled = effective_store_delivery,
        platform_delivery_enabled = effective_platform_delivery,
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
REVOKE ALL ON FUNCTION merchants.set_store_availability(subject uuid, target bigint, expected bigint, accepting boolean, reason text, pickup boolean, delivery boolean, next_schedule_enabled boolean, next_weekly_hours jsonb, next_closed_dates jsonb, next_service_area_ids bigint[], next_store_delivery_enabled boolean, next_platform_delivery_enabled boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.set_store_availability(subject uuid, target bigint, expected bigint, accepting boolean, reason text, pickup boolean, delivery boolean, next_schedule_enabled boolean, next_weekly_hours jsonb, next_closed_dates jsonb, next_service_area_ids bigint[], next_store_delivery_enabled boolean, next_platform_delivery_enabled boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.set_store_availability_with_city(subject uuid, target bigint, expected bigint, accepting boolean, reason text, pickup boolean, delivery boolean, schedule_enabled boolean, weekly_hours jsonb, closed_dates jsonb, service_area_ids bigint[], store_delivery_enabled boolean, platform_delivery_enabled boolean, city bigint, policy text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result bigint;
BEGIN
    IF policy IS NOT NULL AND policy NOT IN ('delivery_only','all_orders') THEN RETURN -3; END IF;
    IF city IS NOT NULL THEN
        PERFORM 1 FROM geography.cities WHERE id=city AND active FOR SHARE;
        IF NOT FOUND THEN RETURN -3; END IF;
    END IF;
    result:=merchants.set_store_availability(subject,target,expected,accepting,reason,pickup,delivery,
        schedule_enabled,weekly_hours,closed_dates,service_area_ids,store_delivery_enabled,platform_delivery_enabled);
    IF result>0 THEN
        UPDATE merchants.store_availability
        SET platform_city_id=coalesce(city,platform_city_id),
            outside_platform_hours_policy=coalesce(policy,outside_platform_hours_policy)
        WHERE store_id=target;
    END IF;
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.set_store_availability_with_city(subject uuid, target bigint, expected bigint, accepting boolean, reason text, pickup boolean, delivery boolean, schedule_enabled boolean, weekly_hours jsonb, closed_dates jsonb, service_area_ids bigint[], store_delivery_enabled boolean, platform_delivery_enabled boolean, city bigint, policy text) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.set_store_availability_with_city(subject uuid, target bigint, expected bigint, accepting boolean, reason text, pickup boolean, delivery boolean, schedule_enabled boolean, weekly_hours jsonb, closed_dates jsonb, service_area_ids bigint[], store_delivery_enabled boolean, platform_delivery_enabled boolean, city bigint, policy text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.store_schedule_open(target bigint, instant timestamp with time zone) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce((
  SELECT merchants.schedule_open_at(a.schedule_enabled,a.weekly_hours,
   ARRAY(SELECT c.local_date FROM merchants.store_schedule_closures c WHERE c.store_id=target),instant)
  FROM merchants.store_availability a
  JOIN merchants.store_drafts d ON d.store_id=a.store_id AND d.stage='published'
  WHERE a.store_id=target
 ),false);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.store_schedule_open(target bigint, instant timestamp with time zone) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.store_schedule_open(target bigint, instant timestamp with time zone) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.valid_schedule_closure_dates(target jsonb) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $_$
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
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.valid_schedule_closure_dates(target jsonb) FROM PUBLIC;
