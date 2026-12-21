-- +goose Up
ALTER TABLE logistics.parcel_requests
    ADD COLUMN captain_person_id bigint REFERENCES identity.people(id);

CREATE INDEX parcel_requests_captain_idx
    ON logistics.parcel_requests(captain_person_id, id DESC)
    WHERE captain_person_id IS NOT NULL;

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
        'operatorNote', p.operator_note,
        'revision', p.revision,
        'createdAt', p.created_at,
        'updatedAt', p.updated_at
    );
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION logistics.captain_list_parcels(subject uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    cap_id bigint;
BEGIN
    SELECT c.person_id INTO cap_id
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id AND c.active
    WHERE l.provider_subject = subject;
    IF cap_id IS NULL THEN
        RETURN NULL;
    END IF;
    RETURN coalesce((
        SELECT jsonb_agg(logistics.parcel_json(p) ORDER BY p.id DESC)
        FROM logistics.parcel_requests p
        WHERE (p.status IN ('requested', 'quoted') AND p.captain_person_id IS NULL)
           OR p.captain_person_id = cap_id
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.captain_list_parcels(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION logistics.captain_list_parcels(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.captain_transition_parcel(
    subject uuid,
    target_id bigint,
    expected_revision bigint,
    action text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    cap_id bigint;
    existing logistics.parcel_requests;
BEGIN
    SELECT c.person_id INTO cap_id
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id AND c.active
    WHERE l.provider_subject = subject;
    IF cap_id IS NULL THEN
        RAISE EXCEPTION 'captain role required' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO existing FROM logistics.parcel_requests WHERE id = target_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF existing.revision <> expected_revision THEN
        RAISE EXCEPTION 'parcel revision conflict' USING ERRCODE = '40001';
    END IF;
    IF action = 'accept'
       AND existing.status IN ('requested', 'quoted')
       AND existing.captain_person_id IS NULL THEN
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
REVOKE ALL ON FUNCTION logistics.captain_transition_parcel(uuid, bigint, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION logistics.captain_transition_parcel(uuid, bigint, bigint, text) TO scope_runtime;

-- +goose Down
-- Forward recovery preserves parcel history.
