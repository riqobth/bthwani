-- +goose Up
-- Filter inactive ride offers and revalidate service areas before Captain acceptance.
-- Assigned rides remain visible and completable to preserve active custody.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.captain_list_rides(subject uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    cap_id bigint;
    available_until timestamptz;
    has_hold boolean;
BEGIN
    SELECT c.person_id, c.available_until INTO cap_id, available_until
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id AND c.active
    WHERE l.provider_subject = subject;
    IF cap_id IS NULL THEN
        RETURN NULL;
    END IF;
    SELECT EXISTS (
        SELECT 1 FROM fulfillment.vehicle_safety_holds h
        WHERE h.captain_person_id = cap_id AND h.released_at IS NULL
    ) INTO has_hold;
    RETURN coalesce((
        SELECT jsonb_agg(CASE WHEN r.captain_person_id = cap_id THEN mobility.ride_json(r)
          ELSE jsonb_build_object('id',r.id,'status',r.status,'revision',r.revision,
            'pickupAreaId',r.pickup_area_id,'dropoffAreaId',r.dropoff_area_id,
            'pickupAreaName',(SELECT a.name || ' — ' || c.name FROM geography.service_areas a JOIN geography.cities c ON c.id=a.city_id WHERE a.id=r.pickup_area_id),'dropoffAreaName',(SELECT a.name || ' — ' || c.name FROM geography.service_areas a JOIN geography.cities c ON c.id=a.city_id WHERE a.id=r.dropoff_area_id),
            'vehicleClass',r.vehicle_class,'createdAt',r.created_at,'updatedAt',r.updated_at) END ORDER BY r.id DESC)
        FROM mobility.rides r
        WHERE (r.status = 'requested' AND NOT has_hold AND available_until > statement_timestamp()
               AND NOT EXISTS (
                   SELECT 1 FROM unnest(ARRAY[r.pickup_area_id, r.dropoff_area_id]) requested(id)
                   LEFT JOIN geography.service_areas a ON a.id = requested.id
                   LEFT JOIN geography.cities c ON c.id = a.city_id
                   WHERE a.active IS DISTINCT FROM true OR c.active IS DISTINCT FROM true
               ))
           OR r.captain_person_id = cap_id
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.captain_transition_ride(subject uuid, target_id bigint, expected_revision bigint, action text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    cap_id bigint;
    available_until timestamptz;
    existing mobility.rides;
BEGIN
    SELECT c.person_id, c.available_until INTO cap_id, available_until
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id AND c.active
    WHERE l.provider_subject = subject
    FOR SHARE OF c;
    IF cap_id IS NULL THEN
        RETURN NULL;
    END IF;
    SELECT * INTO existing FROM mobility.rides WHERE id = target_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF action = 'accept' THEN
        IF available_until IS NULL OR available_until <= clock_timestamp() THEN
            RAISE EXCEPTION 'captain is unavailable for new offers' USING ERRCODE = '40001';
        END IF;
        PERFORM 1 FROM fulfillment.captain_vehicles v
        WHERE v.captain_person_id = cap_id FOR SHARE;
        IF EXISTS (
            SELECT 1 FROM fulfillment.vehicle_safety_holds h
            WHERE h.captain_person_id = cap_id AND h.released_at IS NULL
        ) THEN
            RAISE EXCEPTION 'captain vehicle is under safety hold' USING ERRCODE = '40001';
        END IF;
    END IF;
    IF existing.revision <> expected_revision THEN
        RAISE EXCEPTION 'ride revision conflict' USING ERRCODE = '40001';
    END IF;
    IF action = 'accept' AND existing.status = 'requested' THEN
        BEGIN
            PERFORM geography.require_active_service_areas(existing.pickup_area_id, existing.dropoff_area_id);
        EXCEPTION WHEN invalid_parameter_value THEN
            RAISE EXCEPTION 'ride service area unavailable' USING ERRCODE = '40001';
        END;
        UPDATE mobility.rides
        SET status = 'assigned', captain_person_id = cap_id, revision = revision + 1, updated_at = clock_timestamp()
        WHERE id = target_id RETURNING * INTO existing;
    ELSIF action = 'arrive' AND existing.status = 'assigned' AND existing.captain_person_id = cap_id THEN
        UPDATE mobility.rides
        SET status = 'arrived', revision = revision + 1, updated_at = clock_timestamp()
        WHERE id = target_id RETURNING * INTO existing;
    ELSIF action = 'start' AND existing.status = 'arrived' AND existing.captain_person_id = cap_id THEN
        UPDATE mobility.rides
        SET status = 'in_progress', revision = revision + 1, updated_at = clock_timestamp()
        WHERE id = target_id RETURNING * INTO existing;
    ELSIF action = 'complete' AND existing.status = 'in_progress' AND existing.captain_person_id = cap_id THEN
        UPDATE mobility.rides
        SET status = 'completed', revision = revision + 1, updated_at = clock_timestamp()
        WHERE id = target_id RETURNING * INTO existing;
    ELSE
        RAISE EXCEPTION 'invalid ride transition' USING ERRCODE = '22023';
    END IF;
    RETURN mobility.ride_json(existing);
END;
$$;
-- +goose StatementEnd
-- +goose Down
-- Preserve ride service eligibility enforcement through forward recovery.
