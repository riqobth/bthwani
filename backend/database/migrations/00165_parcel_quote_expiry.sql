-- +goose Up
ALTER TABLE logistics.parcel_requests ADD COLUMN quote_expires_at timestamptz;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION logistics.parcel_json(p logistics.parcel_requests)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path = pg_catalog AS $$
    SELECT jsonb_build_object(
        'id', p.id,
        'customerPersonId', p.customer_person_id,
        'captainPersonId', p.captain_person_id,
        'pickupAreaId', p.pickup_area_id,
        'pickupAddress', p.pickup_address,
        'dropoffAreaId', p.dropoff_area_id,
        'dropoffAddress', p.dropoff_address,
        'recipientName', p.recipient_name,
        'parcelDescription', p.parcel_description,
        'status', p.status,
        'quoteMinor', p.quote_minor,
        'quoteCurrency', p.quote_currency, 'quoteExpiresAt', p.quote_expires_at,
        'operatorNote', p.operator_note,
        'quoteApproved', p.quote_approved_revision IS NOT NULL,
        'revision', p.revision,
        'createdAt', p.created_at,
        'updatedAt', p.updated_at
    );
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION logistics.operator_update_parcel(
    target_id bigint, expected_revision bigint, next_status text,
    q_minor bigint, q_currency text, note text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    existing logistics.parcel_requests;
    norm_currency text := nullif(upper(btrim(q_currency)), '');
    norm_note text := btrim(coalesce(note, ''));
BEGIN
    IF next_status IS NULL OR next_status NOT IN ('quoted', 'cancelled') THEN
        RAISE EXCEPTION 'invalid operator parcel action' USING ERRCODE = '22023';
    END IF;
    IF char_length(norm_note) > 240 OR norm_note ~ '[[:cntrl:]]'
       OR (q_minor IS NULL) <> (norm_currency IS NULL)
       OR (q_minor IS NOT NULL AND (q_minor < 0 OR norm_currency !~ '^[A-Z]{3}$'))
       OR (next_status = 'quoted' AND q_minor IS NULL) THEN
        RAISE EXCEPTION 'invalid parcel quote or note' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO existing FROM logistics.parcel_requests WHERE id = target_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF expected_revision IS NULL OR existing.revision <> expected_revision
       OR existing.status NOT IN ('requested', 'quoted') OR existing.captain_person_id IS NOT NULL THEN
        RAISE EXCEPTION 'parcel revision or custody conflict' USING ERRCODE = '40001';
    END IF;
    IF next_status = 'cancelled' AND q_minor IS NOT NULL
       AND (q_minor IS DISTINCT FROM existing.quote_minor OR norm_currency IS DISTINCT FROM existing.quote_currency) THEN
        RAISE EXCEPTION 'cancellation cannot change quote' USING ERRCODE = '22023';
    END IF;
    UPDATE logistics.parcel_requests
    SET status = next_status,
        quote_minor = CASE WHEN next_status = 'quoted' THEN q_minor ELSE existing.quote_minor END,
        quote_expires_at = NULL,
        quote_currency = CASE WHEN next_status = 'quoted' THEN norm_currency ELSE existing.quote_currency END,
        operator_note = norm_note, quote_approved_revision = NULL, revision = revision + 1, updated_at = clock_timestamp()
    WHERE id = target_id RETURNING * INTO existing;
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
        SELECT jsonb_agg(CASE WHEN p.captain_person_id = cap_id THEN logistics.parcel_json(p)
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
    ELSIF action = 'deliver'
          AND existing.status = 'in_transit'
          AND existing.captain_person_id = cap_id THEN
        UPDATE logistics.parcel_requests
        SET status = 'delivered',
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
 UPDATE logistics.parcel_requests SET quote_approved_revision=revision+1,revision=revision+1,
  updated_at=clock_timestamp() WHERE id=target_id RETURNING * INTO p;
 RETURN logistics.parcel_json(p);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION logistics.operator_update_parcel_expiry(target_id bigint,expected_revision bigint,next_status text,
 q_minor bigint,q_currency text,note text,expires_at timestamptz) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb; p logistics.parcel_requests;
BEGIN
 IF expires_at IS NOT NULL AND (next_status<>'quoted' OR expires_at<=clock_timestamp()) THEN
  RAISE EXCEPTION 'invalid quote deadline' USING ERRCODE='22023';
 END IF;
 result:=logistics.operator_update_parcel(target_id,expected_revision,next_status,q_minor,q_currency,note);
 IF result IS NULL THEN RETURN NULL; END IF;
 IF next_status='quoted' AND expires_at IS NOT NULL THEN
  IF expires_at<=clock_timestamp() THEN RAISE EXCEPTION 'quote deadline passed' USING ERRCODE='22023'; END IF;
  UPDATE logistics.parcel_requests SET quote_expires_at=expires_at WHERE id=target_id RETURNING * INTO p;
  RETURN logistics.parcel_json(p);
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION logistics.operator_update_parcel_expiry(bigint,bigint,text,bigint,text,text,timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION logistics.operator_update_parcel_expiry(bigint,bigint,text,bigint,text,text,timestamptz) TO scope_runtime;
-- +goose Down
-- Preserve quote and consent evidence through forward recovery.
