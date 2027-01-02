-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION logistics.captain_list_parcels(subject uuid) RETURNS jsonb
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
    SELECT EXISTS(
      SELECT 1 FROM fulfillment.vehicle_registry_selections sel
      JOIN fulfillment.registered_vehicle_holds h ON h.vehicle_id = sel.vehicle_id AND h.released_at IS NULL
      WHERE sel.captain_person_id = cap_id
    ) INTO has_hold;
    RETURN coalesce((
        SELECT jsonb_agg(CASE WHEN p.captain_person_id = cap_id THEN
          CASE WHEN p.status = 'in_transit' THEN logistics.parcel_json(p) || jsonb_build_object('handoffCode', p.handoff_code)
               ELSE logistics.parcel_json(p) END || finance.parcel_payment_view(p.id,true)
          ELSE jsonb_build_object(
            'id', p.id, 'status', p.status, 'revision', p.revision,
            'pickupAreaId', p.pickup_area_id, 'dropoffAreaId', p.dropoff_area_id,
            'pickupAreaName', (SELECT a.name || ' — ' || c.name FROM geography.service_areas a JOIN geography.cities c ON c.id = a.city_id WHERE a.id = p.pickup_area_id),
            'dropoffAreaName', (SELECT a.name || ' — ' || c.name FROM geography.service_areas a JOIN geography.cities c ON c.id = a.city_id WHERE a.id = p.dropoff_area_id),
            'itemType', p.item_type, 'sizeClass', p.size_class, 'weightGrams', p.weight_grams, 'fragile', p.fragile,
            'quoteMinor', p.quote_minor, 'quoteCurrency', p.quote_currency, 'quoteExpiresAt', p.quote_expires_at,
            'createdAt', p.created_at, 'updatedAt', p.updated_at
          ) || finance.parcel_payment_view(p.id,true) END ORDER BY p.id DESC)
        FROM logistics.parcel_requests p
        WHERE (p.status = 'quoted' AND fulfillment.captain_service_allows(cap_id,'parcel') AND p.quote_minor IS NOT NULL AND p.captain_person_id IS NULL AND p.quote_approved_revision = p.revision AND EXISTS (SELECT FROM finance.parcel_payments x WHERE x.parcel_id=p.id)
               AND (p.quote_expires_at IS NULL OR p.quote_expires_at > statement_timestamp())
               AND NOT has_hold AND available_until > statement_timestamp()
               AND NOT EXISTS (
                   SELECT 1 FROM unnest(ARRAY[p.pickup_area_id, p.dropoff_area_id]) requested(id)
                   LEFT JOIN geography.service_areas a ON a.id = requested.id
                   LEFT JOIN geography.cities c ON c.id = a.city_id
                   WHERE a.active IS DISTINCT FROM true OR c.active IS DISTINCT FROM true
               ))
           OR p.captain_person_id = cap_id
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.captain_list_parcels(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION logistics.captain_list_parcels(subject uuid) TO scope_runtime;
