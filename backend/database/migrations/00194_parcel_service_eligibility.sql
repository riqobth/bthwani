-- +goose Up
-- Revalidate service areas before new commitments. Existing custody remains recoverable.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION logistics.approve_customer_parcel_quote(subject uuid,target_id bigint,expected_revision bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE person bigint; p logistics.parcel_requests%ROWTYPE;
BEGIN
 SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF person IS NULL THEN RETURN NULL; END IF;
 SELECT * INTO p FROM logistics.parcel_requests WHERE id=target_id AND customer_person_id=person FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF expected_revision IS NULL OR expected_revision<1 OR expected_revision=9223372036854775807 THEN RAISE EXCEPTION 'invalid revision' USING ERRCODE='22023'; END IF;
 IF p.quote_approved_revision=expected_revision+1 THEN RETURN logistics.parcel_json(p); END IF;
 IF p.revision<>expected_revision OR p.status<>'quoted' OR p.quote_minor IS NULL OR p.captain_person_id IS NOT NULL OR (p.quote_expires_at IS NOT NULL AND p.quote_expires_at<=clock_timestamp()) THEN
  RAISE EXCEPTION 'parcel quote changed' USING ERRCODE='40001';
 END IF;
 BEGIN
  PERFORM geography.require_active_service_areas(p.pickup_area_id,p.dropoff_area_id);
 EXCEPTION WHEN invalid_parameter_value THEN
  RAISE EXCEPTION 'parcel service area unavailable' USING ERRCODE='40001';
 END;
 UPDATE logistics.parcel_requests SET quote_approved_revision=revision+1,revision=revision+1,
  updated_at=clock_timestamp() WHERE id=target_id RETURNING * INTO p;
 RETURN logistics.parcel_json(p);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION logistics.captain_transition_parcel(
    subject uuid,
    target_id bigint,
    expected_revision bigint,
    action text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    cap_id bigint;
    available_until timestamptz;
    existing logistics.parcel_requests;
BEGIN
    IF action='deliver' THEN
        RAISE EXCEPTION 'customer confirmation required' USING ERRCODE='40001';
    END IF;
    SELECT c.person_id, c.available_until INTO cap_id, available_until
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id AND c.active
    WHERE l.provider_subject = subject
    FOR SHARE OF c;
    IF cap_id IS NULL THEN
        RAISE EXCEPTION 'captain role required' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO existing FROM logistics.parcel_requests WHERE id = target_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF action='accept' THEN
        IF available_until IS NULL OR available_until<=clock_timestamp() THEN
            RAISE EXCEPTION 'captain is unavailable for new offers' USING ERRCODE='40001';
        END IF;
        PERFORM 1 FROM fulfillment.captain_vehicles v
        WHERE v.captain_person_id=cap_id FOR SHARE;
        IF EXISTS(SELECT 1 FROM fulfillment.vehicle_safety_holds h
                  WHERE h.captain_person_id=cap_id AND h.released_at IS NULL) THEN
            RAISE EXCEPTION 'captain vehicle is under safety hold' USING ERRCODE='40001';
        END IF;
    END IF;
    IF action='accept' AND existing.quote_expires_at IS NOT NULL AND existing.quote_expires_at<=clock_timestamp() THEN
        RAISE EXCEPTION 'parcel quote expired' USING ERRCODE = '40001';
    END IF;
    IF expected_revision IS NULL OR existing.revision <> expected_revision THEN
        RAISE EXCEPTION 'parcel revision conflict' USING ERRCODE = '40001';
    END IF;
    IF action = 'accept'
       AND existing.status = 'quoted' AND existing.quote_minor IS NOT NULL
       AND existing.captain_person_id IS NULL AND existing.quote_approved_revision=existing.revision
       AND (existing.quote_expires_at IS NULL OR existing.quote_expires_at>clock_timestamp()) THEN
        BEGIN
            PERFORM geography.require_active_service_areas(existing.pickup_area_id,existing.dropoff_area_id);
        EXCEPTION WHEN invalid_parameter_value THEN
            RAISE EXCEPTION 'parcel service area unavailable' USING ERRCODE='40001';
        END;
        UPDATE logistics.parcel_requests
        SET status = 'accepted',
            captain_person_id = cap_id,
            revision = revision + 1,
            updated_at = clock_timestamp()
        WHERE id = target_id
        RETURNING * INTO existing;
    ELSIF action = 'pickup'
          AND existing.status = 'accepted'
          AND existing.captain_person_id = cap_id THEN
        UPDATE logistics.parcel_requests
        SET status = 'in_transit',
            revision = revision + 1,
            updated_at = clock_timestamp()
        WHERE id = target_id
        RETURNING * INTO existing;
    ELSE
        RAISE EXCEPTION 'invalid parcel transition' USING ERRCODE = '22023';
    END IF;
    RETURN logistics.parcel_json(existing);
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION logistics.captain_list_parcels(subject uuid)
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
    SELECT EXISTS(SELECT 1 FROM fulfillment.vehicle_safety_holds h
      WHERE h.captain_person_id=cap_id AND h.released_at IS NULL) INTO has_hold;
    RETURN coalesce((
        SELECT jsonb_agg(CASE WHEN p.captain_person_id = cap_id THEN
          CASE WHEN p.status='in_transit' THEN logistics.parcel_json(p) || jsonb_build_object('handoffCode',p.handoff_code)
               ELSE logistics.parcel_json(p) END
          ELSE jsonb_build_object('id',p.id,'status',p.status,'revision',p.revision,
            'pickupAreaId',p.pickup_area_id,'dropoffAreaId',p.dropoff_area_id,
            'pickupAreaName',(SELECT a.name || ' — ' || c.name FROM geography.service_areas a JOIN geography.cities c ON c.id=a.city_id WHERE a.id=p.pickup_area_id),'dropoffAreaName',(SELECT a.name || ' — ' || c.name FROM geography.service_areas a JOIN geography.cities c ON c.id=a.city_id WHERE a.id=p.dropoff_area_id),
            'quoteMinor',p.quote_minor,'quoteCurrency',p.quote_currency,'quoteExpiresAt',p.quote_expires_at,'createdAt',p.created_at,'updatedAt',p.updated_at) END ORDER BY p.id DESC)
        FROM logistics.parcel_requests p
        WHERE (p.status = 'quoted' AND p.quote_minor IS NOT NULL AND p.captain_person_id IS NULL AND p.quote_approved_revision=p.revision AND (p.quote_expires_at IS NULL OR p.quote_expires_at>statement_timestamp())
               AND NOT has_hold AND available_until > statement_timestamp())
           OR p.captain_person_id = cap_id
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
-- +goose Down
-- Preserve commitments and enforce eligibility through forward recovery.
