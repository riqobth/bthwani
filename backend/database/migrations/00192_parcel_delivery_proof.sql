-- +goose Up
ALTER TABLE logistics.parcel_requests ADD COLUMN handoff_code text,
    ADD COLUMN proof_retry_after timestamptz;
UPDATE logistics.parcel_requests SET handoff_code=left(gen_random_uuid()::text,8)
WHERE status='in_transit';
ALTER TABLE logistics.parcel_requests ADD CONSTRAINT parcel_handoff_in_custody
    CHECK ((status='in_transit')=(handoff_code IS NOT NULL));

-- +goose StatementBegin
CREATE FUNCTION logistics.rotate_parcel_handoff() RETURNS trigger
LANGUAGE plpgsql SET search_path=pg_catalog AS $$
BEGIN
    NEW.handoff_code:=CASE WHEN NEW.status='in_transit' THEN left(gen_random_uuid()::text,8) END;
    NEW.proof_retry_after:=NULL;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.rotate_parcel_handoff() FROM PUBLIC;
CREATE TRIGGER rotate_parcel_handoff BEFORE UPDATE OF status ON logistics.parcel_requests
FOR EACH ROW WHEN (OLD.status<>NEW.status) EXECUTE FUNCTION logistics.rotate_parcel_handoff();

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
    IF action = 'accept' AND (available_until IS NULL OR available_until <= clock_timestamp()) THEN
        RAISE EXCEPTION 'captain is unavailable for new offers' USING ERRCODE = '40001';
    END IF;
    IF action='accept' AND existing.quote_expires_at IS NOT NULL AND existing.quote_expires_at<=clock_timestamp() THEN
        RAISE EXCEPTION 'parcel quote expired' USING ERRCODE = '40001';
    END IF;
    IF existing.revision <> expected_revision THEN
        RAISE EXCEPTION 'parcel revision conflict' USING ERRCODE = '40001';
    END IF;
    IF action = 'accept'
       AND existing.status = 'quoted' AND existing.quote_minor IS NOT NULL
       AND existing.captain_person_id IS NULL AND existing.quote_approved_revision=existing.revision
       AND (existing.quote_expires_at IS NULL OR existing.quote_expires_at>clock_timestamp()) THEN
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
BEGIN
    SELECT c.person_id, c.available_until INTO cap_id, available_until
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id AND c.active
    WHERE l.provider_subject = subject;
    IF cap_id IS NULL THEN
        RETURN NULL;
    END IF;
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
               AND available_until > statement_timestamp())
           OR p.captain_person_id = cap_id
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION logistics.confirm_customer_parcel_delivery(subject uuid,target_id bigint,expected_revision bigint,proof text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE person bigint; p logistics.parcel_requests%ROWTYPE;
BEGIN
    SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
    IF person IS NULL THEN RETURN NULL; END IF;
    SELECT * INTO p FROM logistics.parcel_requests WHERE id=target_id AND customer_person_id=person FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF expected_revision IS NULL OR expected_revision<1 OR expected_revision=9223372036854775807
       OR proof IS NULL OR proof !~ '^[0-9a-f]{8}$' THEN
        RAISE EXCEPTION 'invalid confirmation' USING ERRCODE='22023';
    END IF;
    IF p.status='delivered' AND p.revision=expected_revision+1 THEN RETURN logistics.parcel_json(p); END IF;
    IF p.status<>'in_transit' OR p.revision<>expected_revision THEN
        RAISE EXCEPTION 'parcel changed' USING ERRCODE='40001';
    END IF;
    IF p.proof_retry_after>clock_timestamp() THEN RETURN '{"proofRejected":true}'::jsonb; END IF;
    IF p.handoff_code IS DISTINCT FROM proof THEN
        UPDATE logistics.parcel_requests SET proof_retry_after=clock_timestamp()+interval '3 seconds' WHERE id=target_id;
        RETURN '{"proofRejected":true}'::jsonb;
    END IF;
    UPDATE logistics.parcel_requests SET status='delivered',revision=revision+1,updated_at=clock_timestamp()
    WHERE id=target_id RETURNING * INTO p;
    RETURN logistics.parcel_json(p);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.confirm_customer_parcel_delivery(uuid,bigint,bigint,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION logistics.confirm_customer_parcel_delivery(uuid,bigint,bigint,text) TO scope_runtime;
-- +goose Down
-- Preserve custody and confirmation evidence through forward recovery.
