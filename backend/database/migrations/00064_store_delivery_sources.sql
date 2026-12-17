-- +goose Up
ALTER TABLE merchants.store_availability
    ADD COLUMN store_delivery_enabled boolean NOT NULL DEFAULT true,
    ADD COLUMN platform_delivery_enabled boolean NOT NULL DEFAULT true,
    ADD CONSTRAINT store_availability_delivery_source_check
        CHECK (NOT delivery_enabled OR store_delivery_enabled OR platform_delivery_enabled);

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
           ), '[]'::jsonb) AS service_areas,
           a.store_delivery_enabled,
           a.platform_delivery_enabled
    FROM merchants.store_availability a
    JOIN merchants.store_owners o ON o.store_id = a.store_id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id
    JOIN identity.store_access_grants g ON g.store_id = a.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL;

CREATE OR REPLACE VIEW merchants.direct_stores AS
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
           ), '[]'::jsonb) AS service_areas,
           a.store_delivery_enabled,
           a.platform_delivery_enabled
    FROM merchants.store_drafts d
    JOIN merchants.stores s ON s.id = d.store_id
    JOIN merchants.store_owners o ON o.store_id = s.id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    JOIN merchants.store_availability a ON a.store_id = s.id
    WHERE d.stage = 'published';

CREATE OR REPLACE VIEW merchants.published_stores AS
    SELECT p.* FROM merchants.direct_stores p
    JOIN merchants.store_drafts d ON d.store_id = p.id AND d.marketplace_eligible;

DROP FUNCTION merchants.set_store_availability(uuid,bigint,bigint,boolean,text,boolean,boolean,boolean,jsonb,jsonb,bigint[]);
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
    next_service_area_ids bigint[] DEFAULT NULL,
    next_store_delivery_enabled boolean DEFAULT NULL,
    next_platform_delivery_enabled boolean DEFAULT NULL
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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
REVOKE ALL ON FUNCTION merchants.set_store_availability(uuid,bigint,bigint,boolean,text,boolean,boolean,boolean,jsonb,jsonb,bigint[],boolean,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION merchants.set_store_availability(uuid,bigint,bigint,boolean,text,boolean,boolean,boolean,jsonb,jsonb,bigint[],boolean,boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.create_order_with_delivery_source(
    subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[],
    handover_method text, service_area_id bigint, delivery_address text, recipient_name text,
    requested_source text
) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    existing_order bigint;
    order_id bigint;
    existing_source text;
    store_pool_ok boolean;
    platform_pool_ok boolean;
BEGIN
    IF requested_source IS NOT NULL AND requested_source NOT IN ('bthwani', 'store') THEN RETURN -2; END IF;
    IF handover_method = 'delivery' AND requested_source IS NULL THEN RETURN -2; END IF;
    IF handover_method IS DISTINCT FROM 'delivery' AND requested_source IS NOT NULL THEN RETURN -2; END IF;

    PERFORM 1 FROM identity.identity_links l
    JOIN identity.people p ON p.id = l.person_id
    WHERE l.provider_subject = subject
    FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RETURN -4; END IF;

    existing_order := commerce.customer_order_request(subject, request_key);
    IF existing_order <= 0 AND handover_method = 'delivery' THEN
        SELECT a.store_delivery_enabled, a.platform_delivery_enabled
        INTO store_pool_ok, platform_pool_ok
        FROM merchants.store_availability a
        WHERE a.store_id = target_store;
        IF FOUND AND ((requested_source = 'store' AND NOT store_pool_ok)
                   OR (requested_source = 'bthwani' AND NOT platform_pool_ok)) THEN
            RETURN -1;
        END IF;
    END IF;

    order_id := commerce.create_order(subject, target_store, request_key, item_ids, quantities,
        handover_method, service_area_id, delivery_address, recipient_name);
    IF order_id <= 0 OR requested_source IS NULL THEN RETURN order_id; END IF;

    IF existing_order > 0 THEN
        SELECT o.delivery_source INTO existing_source FROM commerce.orders o WHERE o.id = order_id;
        IF existing_source IS DISTINCT FROM requested_source THEN RETURN -1; END IF;
    ELSE
        UPDATE commerce.orders o SET delivery_source = requested_source
        WHERE o.id = order_id AND o.handover_method = 'delivery';
        IF NOT FOUND THEN RETURN -1; END IF;
    END IF;
    RETURN order_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_order_with_delivery_source(uuid,bigint,uuid,bigint[],integer[],text,bigint,text,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION commerce.create_order_with_delivery_source(uuid,bigint,uuid,bigint[],integer[],text,bigint,text,text,text) TO scope_runtime;

-- +goose Down
-- Non-reversible schema hardening.
