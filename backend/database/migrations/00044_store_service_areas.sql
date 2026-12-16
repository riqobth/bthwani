-- +goose Up
-- Store-declared target service areas referencing active Operator-managed geography.
-- Declaring a service area does not create geometric boundaries or authorize delivery rates.
CREATE TABLE merchants.store_service_areas (
    store_id bigint NOT NULL REFERENCES merchants.store_availability(store_id) ON DELETE CASCADE,
    service_area_id bigint NOT NULL REFERENCES geography.service_areas(id),
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (store_id, service_area_id)
);
CREATE INDEX store_service_areas_area_idx ON merchants.store_service_areas (service_area_id, store_id);
REVOKE ALL ON merchants.store_service_areas FROM PUBLIC, scope_runtime;

-- Bounded, unique, safe-integer list of service area IDs.
-- +goose StatementBegin
CREATE FUNCTION merchants.valid_service_area_ids(target bigint[])
RETURNS boolean LANGUAGE plpgsql IMMUTABLE SET search_path = pg_catalog AS $$
BEGIN
    IF target IS NULL OR cardinality(target) > 200 THEN
        RETURN false;
    END IF;
    IF EXISTS (
        SELECT 1 FROM unnest(target) AS x
        WHERE x IS NULL OR x < 1 OR x > 9007199254740991
    ) THEN
        RETURN false;
    END IF;
    RETURN (SELECT count(DISTINCT x) = cardinality(target) FROM unnest(target) AS x);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.valid_service_area_ids(bigint[]) FROM PUBLIC;

CREATE OR REPLACE VIEW merchants.owner_availability AS
    SELECT l.provider_subject, a.store_id, a.accepting_orders, a.pause_reason, a.revision,
           a.pickup_enabled, a.delivery_enabled, a.schedule_enabled,
           CASE WHEN a.schedule_enabled THEN merchants.store_schedule_open(a.store_id, now()) ELSE true END AS open_now,
           'Asia/Aden'::text AS time_zone, a.weekly_hours,
           COALESCE((SELECT jsonb_agg(to_char(c.local_date, 'YYYY-MM-DD') ORDER BY c.local_date)
                     FROM merchants.store_schedule_closures c WHERE c.store_id = a.store_id), '[]'::jsonb) AS closed_dates,
           COALESCE((
               SELECT jsonb_agg(
                   jsonb_build_object(
                       'cityId', c.id,
                       'countryCode', c.country_code,
                       'cityName', c.name,
                       'serviceAreaId', sa.id,
                       'serviceAreaName', sa.name
                   )
                   ORDER BY c.country_code, lower(c.name), c.id, lower(sa.name), sa.id
               )
               FROM merchants.store_service_areas ssa
               JOIN geography.service_areas sa ON sa.id = ssa.service_area_id AND sa.active
               JOIN geography.cities c ON c.id = sa.city_id AND c.active
               WHERE ssa.store_id = a.store_id
           ), '[]'::jsonb) AS service_areas
    FROM merchants.store_availability a
    JOIN merchants.store_owners o ON o.store_id = a.store_id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id
    JOIN identity.store_access_grants g ON g.store_id = a.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL;

CREATE OR REPLACE VIEW merchants.published_stores AS
    SELECT s.id, s.name, d.city, d.address, d.activity, a.accepting_orders, a.pause_reason,
           a.pickup_enabled, a.delivery_enabled, a.schedule_enabled,
           merchants.store_schedule_open(a.store_id, now()) AS open_now,
           'Asia/Aden'::text AS time_zone, a.weekly_hours,
           COALESCE((
               SELECT jsonb_agg(
                   jsonb_build_object(
                       'cityId', c.id,
                       'countryCode', c.country_code,
                       'cityName', c.name,
                       'serviceAreaId', sa.id,
                       'serviceAreaName', sa.name
                   )
                   ORDER BY c.country_code, lower(c.name), c.id, lower(sa.name), sa.id
               )
               FROM merchants.store_service_areas ssa
               JOIN geography.service_areas sa ON sa.id = ssa.service_area_id AND sa.active
               JOIN geography.cities c ON c.id = sa.city_id AND c.active
               WHERE ssa.store_id = s.id
           ), '[]'::jsonb) AS service_areas
    FROM merchants.store_drafts d
    JOIN merchants.stores s ON s.id = d.store_id
    JOIN merchants.store_owners o ON o.store_id = s.id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    JOIN merchants.store_availability a ON a.store_id = s.id
    WHERE d.stage = 'published';

DROP FUNCTION merchants.set_store_availability(uuid,bigint,bigint,boolean,text,boolean,boolean,boolean,jsonb,jsonb);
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
    next_closed_dates jsonb DEFAULT NULL,
    next_service_area_ids bigint[] DEFAULT NULL
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    current_row merchants.store_availability%ROWTYPE;
    matched_areas integer;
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
REVOKE ALL ON FUNCTION merchants.set_store_availability(uuid,bigint,bigint,boolean,text,boolean,boolean,boolean,jsonb,jsonb,bigint[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION merchants.set_store_availability(uuid,bigint,bigint,boolean,text,boolean,boolean,boolean,jsonb,jsonb,bigint[]) TO scope_runtime;
