-- +goose Up
-- Add delivery exception and return lifecycle to parcel custody.
-- +goose StatementBegin
DO $$
DECLARE
    c_name text;
BEGIN
    SELECT con.conname INTO c_name
    FROM pg_constraint con
    JOIN pg_class rel ON rel.oid = con.conrelid
    JOIN pg_namespace nsp ON nsp.oid = rel.relnamespace
    WHERE nsp.nspname = 'logistics'
      AND rel.relname = 'parcel_requests'
      AND con.contype = 'c'
      AND pg_get_constraintdef(con.oid) LIKE '%in_transit%'
      AND pg_get_constraintdef(con.oid) LIKE '%delivered%'
      AND pg_get_constraintdef(con.oid) LIKE '%cancelled%';
    IF c_name IS NOT NULL THEN
        EXECUTE format('ALTER TABLE logistics.parcel_requests DROP CONSTRAINT %I', c_name);
    END IF;
END;
$$;
-- +goose StatementEnd

ALTER TABLE logistics.parcel_requests
    ADD CONSTRAINT parcel_requests_status_check
        CHECK (status IN ('requested', 'quoted', 'accepted', 'in_transit', 'exception', 'delivered', 'returned', 'cancelled')),
    ADD COLUMN exception_reason text
        CHECK (exception_reason IS NULL OR exception_reason IN ('recipient_unavailable', 'invalid_address', 'recipient_refused', 'damaged', 'other')),
    ADD COLUMN exception_note text NOT NULL DEFAULT ''
        CHECK (char_length(exception_note) <= 240 AND exception_note !~ '[[:cntrl:]]'),
    ADD COLUMN exception_count integer NOT NULL DEFAULT 0
        CHECK (exception_count >= 0),
    ADD COLUMN exception_at timestamptz,
    ADD CONSTRAINT parcel_exception_recorded
        CHECK (
            (status NOT IN ('exception', 'returned') OR (exception_count >= 1 AND exception_reason IS NOT NULL AND exception_at IS NOT NULL))
            AND ((exception_count = 0) = (exception_reason IS NULL))
            AND ((exception_count = 0) = (exception_at IS NULL))
        );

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
        'quoteCurrency', p.quote_currency,
        'quoteExpiresAt', p.quote_expires_at,
        'operatorNote', p.operator_note,
        'quoteApproved', p.quote_approved_revision IS NOT NULL,
        'exceptionReason', p.exception_reason,
        'exceptionNote', p.exception_note,
        'exceptionCount', p.exception_count,
        'exceptionAt', p.exception_at,
        'revision', p.revision,
        'createdAt', p.created_at,
        'updatedAt', p.updated_at
    );
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION logistics.customer_parcel_history(subject uuid, before_id bigint, exact_id bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE person bigint; active jsonb; items jsonb; more boolean;
BEGIN
 SELECT person_id INTO person FROM identity.identity_links WHERE provider_subject=subject;
 IF person IS NULL THEN RETURN NULL; END IF;
 SELECT coalesce(jsonb_agg(logistics.parcel_json(r) ORDER BY r.id DESC),'[]'::jsonb)
 INTO active FROM logistics.parcel_requests r
 WHERE r.customer_person_id=person AND r.status NOT IN ('delivered','returned','cancelled');
 SELECT coalesce(jsonb_agg(logistics.parcel_json(item) ORDER BY id DESC) FILTER (WHERE n<=20),'[]'::jsonb),
  count(*)>20 INTO items,more FROM (
   SELECT r AS item,r.id,row_number() OVER (ORDER BY r.id DESC) n
   FROM logistics.parcel_requests r WHERE r.customer_person_id=person
    AND r.status IN ('delivered','returned','cancelled') AND (before_id IS NULL OR r.id<before_id)
    AND (exact_id IS NULL OR r.id=exact_id) ORDER BY r.id DESC LIMIT 21
  ) page;
 RETURN jsonb_build_object('active',active,'items',items,'more',more);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION logistics.captain_report_parcel_exception(
    subject uuid,
    target_id bigint,
    expected_revision bigint,
    reason text,
    note text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    cap_id bigint;
    existing logistics.parcel_requests;
    norm_note text := btrim(coalesce(note, ''));
BEGIN
    SELECT c.person_id INTO cap_id
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id AND c.active
    WHERE l.provider_subject = subject
    FOR SHARE OF c;
    IF cap_id IS NULL THEN
        RAISE EXCEPTION 'captain role required' USING ERRCODE = '42501';
    END IF;
    IF reason IS NULL OR reason NOT IN ('recipient_unavailable', 'invalid_address', 'recipient_refused', 'damaged', 'other') THEN
        RAISE EXCEPTION 'invalid parcel exception reason' USING ERRCODE = '22023';
    END IF;
    IF char_length(norm_note) > 240 OR norm_note ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid parcel exception note' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO existing FROM logistics.parcel_requests WHERE id = target_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF expected_revision IS NULL OR existing.revision <> expected_revision THEN
        RAISE EXCEPTION 'parcel revision conflict' USING ERRCODE = '40001';
    END IF;
    IF existing.status <> 'in_transit' OR existing.captain_person_id IS DISTINCT FROM cap_id THEN
        RAISE EXCEPTION 'invalid parcel exception transition' USING ERRCODE = '22023';
    END IF;
    UPDATE logistics.parcel_requests
    SET status = 'exception',
        exception_reason = reason,
        exception_note = norm_note,
        exception_count = exception_count + 1,
        exception_at = clock_timestamp(),
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE id = target_id
    RETURNING * INTO existing;
    RETURN logistics.parcel_json(existing);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.captain_report_parcel_exception(uuid,bigint,bigint,text,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION logistics.captain_report_parcel_exception(uuid,bigint,bigint,text,text) TO scope_runtime;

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
    ELSIF action = 'retry_delivery'
          AND existing.status = 'exception'
          AND existing.captain_person_id = cap_id THEN
        UPDATE logistics.parcel_requests
        SET status = 'in_transit',
            revision = revision + 1,
            updated_at = clock_timestamp()
        WHERE id = target_id
        RETURNING * INTO existing;
    ELSIF action = 'mark_returned'
          AND existing.status = 'exception'
          AND existing.captain_person_id = cap_id THEN
        UPDATE logistics.parcel_requests
        SET status = 'returned',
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

-- +goose Down
-- Preserve exception and return audit history through forward recovery.
