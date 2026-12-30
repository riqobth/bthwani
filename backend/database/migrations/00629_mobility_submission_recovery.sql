-- +goose Up
-- Preserve original request identity after an accepted destination change.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.request_ride(subject uuid, p_area bigint, p_addr text, d_area bigint, d_addr text, v_class text, req uuid, p_access_note text, p_lat double precision, p_lng double precision, d_access_note text, d_lat double precision, d_lng double precision, s_area bigint, s_addr text, s_access_note text, s_lat double precision, s_lng double precision) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    person_id bigint;
    row_out mobility.rides;
    norm_p text := btrim(coalesce(p_addr, ''));
    norm_d text := btrim(coalesce(d_addr, ''));
    norm_p_note text := nullif(btrim(coalesce(p_access_note, '')), '');
    norm_d_note text := nullif(btrim(coalesce(d_access_note, '')), '');
    norm_s text := nullif(btrim(coalesce(s_addr, '')), '');
    norm_s_note text := nullif(btrim(coalesce(s_access_note, '')), '');
BEGIN
    SELECT l.person_id INTO person_id FROM identity.identity_links l WHERE l.provider_subject = subject;
    IF person_id IS NULL THEN
        RETURN NULL;
    END IF;
    IF req = '00000000-0000-0000-0000-000000000000'::uuid THEN
        RAISE EXCEPTION 'invalid request ID' USING ERRCODE = '22023';
    END IF;
    IF p_area IS NULL OR p_area <= 0 OR d_area IS NULL OR d_area <= 0 THEN
        RAISE EXCEPTION 'invalid service area' USING ERRCODE = '22023';
    END IF;
    IF char_length(norm_p) NOT BETWEEN 1 AND 240 OR norm_p ~ '[[:cntrl:]]'
       OR char_length(norm_d) NOT BETWEEN 1 AND 240 OR norm_d ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid ride address' USING ERRCODE = '22023';
    END IF;
    IF (s_area IS NULL) IS DISTINCT FROM (norm_s IS NULL) OR (s_area IS NOT NULL AND s_area <= 0) OR (norm_s IS NOT NULL AND (char_length(norm_s) NOT BETWEEN 1 AND 240 OR norm_s ~ '[[:cntrl:]]')) THEN RAISE EXCEPTION 'invalid intermediate stop' USING ERRCODE = '22023'; END IF;
    IF v_class IS NULL OR v_class NOT IN ('economy', 'comfort', 'motorcycle') THEN
        RAISE EXCEPTION 'invalid vehicle class' USING ERRCODE = '22023';
    END IF;
    IF (norm_p_note IS NOT NULL AND (char_length(norm_p_note) > 160 OR norm_p_note ~ '[[:cntrl:]]'))
       OR (norm_d_note IS NOT NULL AND (char_length(norm_d_note) > 160 OR norm_d_note ~ '[[:cntrl:]]')) OR (norm_s_note IS NOT NULL AND (s_area IS NULL OR char_length(norm_s_note) > 160 OR norm_s_note ~ '[[:cntrl:]]')) THEN
        RAISE EXCEPTION 'invalid ride access note' USING ERRCODE = '22023';
    END IF;
    IF (p_lat IS NULL) IS DISTINCT FROM (p_lng IS NULL)
       OR (p_lat IS NOT NULL AND (p_lat <> p_lat OR p_lng <> p_lng OR p_lat < -90 OR p_lat > 90 OR p_lng < -180 OR p_lng > 180)) THEN
        RAISE EXCEPTION 'invalid pickup coordinates' USING ERRCODE = '22023';
    END IF;
    IF (s_lat IS NULL) IS DISTINCT FROM (s_lng IS NULL) OR (s_lat IS NOT NULL AND (s_area IS NULL OR s_lat <> s_lat OR s_lng <> s_lng OR s_lat < -90 OR s_lat > 90 OR s_lng < -180 OR s_lng > 180)) THEN RAISE EXCEPTION 'invalid intermediate stop coordinates' USING ERRCODE = '22023'; END IF;
    IF (d_lat IS NULL) IS DISTINCT FROM (d_lng IS NULL)
       OR (d_lat IS NOT NULL AND (d_lat <> d_lat OR d_lng <> d_lng OR d_lat < -90 OR d_lat > 90 OR d_lng < -180 OR d_lng > 180)) THEN
        RAISE EXCEPTION 'invalid dropoff coordinates' USING ERRCODE = '22023';
    END IF;
    INSERT INTO mobility.rides (
        customer_person_id, pickup_area_id, pickup_address, dropoff_area_id, dropoff_address,
        vehicle_class, request_id,
        pickup_access_note, pickup_latitude, pickup_longitude,
        dropoff_access_note, dropoff_latitude, dropoff_longitude, intermediate_area_id, intermediate_address, intermediate_access_note, intermediate_latitude, intermediate_longitude
    ) VALUES (
        person_id, p_area, norm_p, d_area, norm_d,
        v_class, req,
        norm_p_note, p_lat, p_lng,
        norm_d_note, d_lat, d_lng, s_area, norm_s, norm_s_note, s_lat, s_lng
    ) ON CONFLICT (customer_person_id, request_id) DO NOTHING RETURNING * INTO row_out;
    IF NOT FOUND THEN
        SELECT r.* INTO STRICT row_out
        FROM mobility.rides r
        WHERE r.customer_person_id = person_id AND r.request_id = req;
        IF (row_out.pickup_area_id,row_out.pickup_address,row_out.vehicle_class,
            row_out.pickup_access_note,row_out.pickup_latitude,row_out.pickup_longitude,
            row_out.intermediate_area_id,row_out.intermediate_address,row_out.intermediate_access_note,
            row_out.intermediate_latitude,row_out.intermediate_longitude)
           IS DISTINCT FROM (p_area,norm_p,v_class,norm_p_note,p_lat,p_lng,s_area,norm_s,norm_s_note,s_lat,s_lng)
         OR coalesce((SELECT c.original_terms - 'fareMinor' - 'currency'
              FROM mobility.ride_destination_changes c WHERE c.ride_id=row_out.id AND c.state='accepted'
              ORDER BY c.applied_revision LIMIT 1),
              jsonb_strip_nulls(jsonb_build_object('areaId',row_out.dropoff_area_id,'address',row_out.dropoff_address,
               'accessNote',row_out.dropoff_access_note,'latitude',row_out.dropoff_latitude,'longitude',row_out.dropoff_longitude)))
           IS DISTINCT FROM jsonb_strip_nulls(jsonb_build_object('areaId',d_area,'address',norm_d,
               'accessNote',norm_d_note,'latitude',d_lat,'longitude',d_lng)) THEN
            RAISE EXCEPTION 'ride request ID already used for a different intent' USING ERRCODE = '23505';
        END IF;
    ELSE
        PERFORM geography.require_active_service_areas(p_area, d_area);
        IF s_area IS NOT NULL THEN PERFORM geography.require_active_service_areas(p_area, s_area); PERFORM geography.require_active_service_areas(s_area, d_area); END IF;
    END IF;
    RETURN mobility.ride_json(row_out);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.request_ride(subject uuid, p_area bigint, p_addr text, d_area bigint, d_addr text, v_class text, req uuid, p_access_note text, p_lat double precision, p_lng double precision, d_access_note text, d_lat double precision, d_lng double precision, s_area bigint, s_addr text, s_access_note text, s_lat double precision, s_lng double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.request_ride(subject uuid, p_area bigint, p_addr text, d_area bigint, d_addr text, v_class text, req uuid, p_access_note text, p_lat double precision, p_lng double precision, d_access_note text, d_lat double precision, d_lng double precision, s_area bigint, s_addr text, s_access_note text, s_lat double precision, s_lng double precision) TO scope_runtime;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION mobility.captain_list_rides(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
        SELECT 1 FROM fulfillment.vehicle_registry_selections sel
        JOIN fulfillment.registered_vehicle_holds h ON h.vehicle_id = sel.vehicle_id AND h.released_at IS NULL
        WHERE sel.captain_person_id = cap_id
    ) INTO has_hold;
    RETURN coalesce((
        SELECT jsonb_agg(CASE WHEN r.captain_person_id = cap_id THEN mobility.ride_json(r)
          ELSE jsonb_build_object('id',r.id,'status',r.status,'revision',r.revision,
            'pickupAreaId',r.pickup_area_id,'dropoffAreaId',r.dropoff_area_id,
            'intermediateAreaId',r.intermediate_area_id,
            'intermediateAreaName',(SELECT a.name || ' — ' || c.name FROM geography.service_areas a JOIN geography.cities c ON c.id=a.city_id WHERE a.id=r.intermediate_area_id),
            'pickupAreaName',(SELECT a.name || ' — ' || c.name FROM geography.service_areas a JOIN geography.cities c ON c.id=a.city_id WHERE a.id=r.pickup_area_id),'dropoffAreaName',(SELECT a.name || ' — ' || c.name FROM geography.service_areas a JOIN geography.cities c ON c.id=a.city_id WHERE a.id=r.dropoff_area_id),
            'vehicleClass',r.vehicle_class,'fareMinor',r.fare_minor,'fareCurrency',r.fare_currency,
            'offerEstimateMinor',(mobility.ride_offer_estimate(r)->>'estimatedTotalMinor')::bigint,
            'offerCeilingMinor',(mobility.ride_offer_estimate(r)->>'estimatedTotalMinor')::bigint*2,
            'offerCurrency','YER','myOffer',(SELECT mobility.ride_offer_json(o) FROM mobility.ride_fare_offers o
              WHERE o.ride_id=r.id AND o.captain_id=cap_id),
            'createdAt',r.created_at,'updatedAt',r.updated_at) END ORDER BY r.id DESC)
        FROM mobility.rides r
        WHERE (r.status = 'requested' AND NOT has_hold AND fulfillment.captain_shift_allows_assignment(cap_id) AND available_until > statement_timestamp()
               AND NOT EXISTS (
                   SELECT 1 FROM unnest(array_remove(ARRAY[r.pickup_area_id, r.dropoff_area_id, r.intermediate_area_id],NULL)) requested(id)
                   LEFT JOIN geography.service_areas a ON a.id = requested.id
                   LEFT JOIN geography.cities c ON c.id = a.city_id
                   WHERE a.active IS DISTINCT FROM true OR c.active IS DISTINCT FROM true
               ))
           OR r.captain_person_id = cap_id
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.captain_list_rides(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION mobility.captain_list_rides(subject uuid) TO scope_runtime;
