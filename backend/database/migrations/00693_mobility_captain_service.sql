-- +goose Up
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
        WHERE (r.status = 'requested' AND fulfillment.captain_service_allows(cap_id,'ride') AND NOT has_hold AND fulfillment.captain_shift_allows_assignment(cap_id) AND available_until > statement_timestamp()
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
