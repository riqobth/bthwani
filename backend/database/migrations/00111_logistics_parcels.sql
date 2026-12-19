-- +goose Up
CREATE SCHEMA logistics;
REVOKE ALL ON SCHEMA logistics FROM PUBLIC;
GRANT USAGE ON SCHEMA logistics TO scope_runtime;

CREATE TABLE logistics.parcel_requests (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    customer_person_id bigint NOT NULL REFERENCES identity.people(id),
    pickup_area_id bigint NOT NULL,
    pickup_address text NOT NULL CHECK (pickup_address = btrim(pickup_address) AND char_length(pickup_address) BETWEEN 1 AND 240 AND pickup_address !~ '[[:cntrl:]]'),
    dropoff_area_id bigint NOT NULL,
    dropoff_address text NOT NULL CHECK (dropoff_address = btrim(dropoff_address) AND char_length(dropoff_address) BETWEEN 1 AND 240 AND dropoff_address !~ '[[:cntrl:]]'),
    recipient_name text NOT NULL CHECK (recipient_name = btrim(recipient_name) AND char_length(recipient_name) BETWEEN 1 AND 100 AND recipient_name !~ '[[:cntrl:]]'),
    parcel_description text NOT NULL CHECK (parcel_description = btrim(parcel_description) AND char_length(parcel_description) BETWEEN 1 AND 200 AND parcel_description !~ '[[:cntrl:]]'),
    status text NOT NULL DEFAULT 'requested' CHECK (status IN ('requested', 'quoted', 'accepted', 'in_transit', 'delivered', 'cancelled')),
    quote_minor bigint CHECK (quote_minor IS NULL OR quote_minor >= 0),
    quote_currency text CHECK (quote_currency IS NULL OR quote_currency ~ '^[A-Z]{3}$'),
    operator_note text NOT NULL DEFAULT '' CHECK (char_length(operator_note) <= 240),
    revision bigint NOT NULL DEFAULT 1 CHECK (revision >= 1),
    created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    CHECK ((quote_minor IS NULL) = (quote_currency IS NULL))
);
CREATE INDEX parcel_requests_customer_idx ON logistics.parcel_requests(customer_person_id, id DESC);
REVOKE ALL ON ALL TABLES IN SCHEMA logistics FROM PUBLIC, scope_runtime;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA logistics FROM PUBLIC, scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.parcel_json(p logistics.parcel_requests)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path = pg_catalog AS $$
    SELECT jsonb_build_object(
        'id', p.id,
        'customerPersonId', p.customer_person_id,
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
REVOKE ALL ON FUNCTION logistics.parcel_json(logistics.parcel_requests) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION logistics.create_parcel_request(
    subject uuid,
    p_area bigint,
    p_addr text,
    d_area bigint,
    d_addr text,
    recip text,
    descr text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    person_id bigint;
    row_out logistics.parcel_requests;
    norm_p text := btrim(coalesce(p_addr, ''));
    norm_d text := btrim(coalesce(d_addr, ''));
    norm_r text := btrim(coalesce(recip, ''));
    norm_desc text := btrim(coalesce(descr, ''));
BEGIN
    SELECT l.person_id INTO person_id FROM identity.identity_links l WHERE l.provider_subject = subject;
    IF person_id IS NULL THEN
        RETURN NULL;
    END IF;
    IF p_area IS NULL OR p_area <= 0 OR d_area IS NULL OR d_area <= 0 THEN
        RAISE EXCEPTION 'invalid service area' USING ERRCODE = '22023';
    END IF;
    IF char_length(norm_p) NOT BETWEEN 1 AND 240 OR norm_p ~ '[[:cntrl:]]'
       OR char_length(norm_d) NOT BETWEEN 1 AND 240 OR norm_d ~ '[[:cntrl:]]'
       OR char_length(norm_r) NOT BETWEEN 1 AND 100 OR norm_r ~ '[[:cntrl:]]'
       OR char_length(norm_desc) NOT BETWEEN 1 AND 200 OR norm_desc ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid parcel fields' USING ERRCODE = '22023';
    END IF;
    INSERT INTO logistics.parcel_requests (
        customer_person_id, pickup_area_id, pickup_address, dropoff_area_id, dropoff_address, recipient_name, parcel_description
    ) VALUES (
        person_id, p_area, norm_p, d_area, norm_d, norm_r, norm_desc
    ) RETURNING * INTO row_out;
    RETURN logistics.parcel_json(row_out);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.create_parcel_request(uuid, bigint, text, bigint, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION logistics.create_parcel_request(uuid, bigint, text, bigint, text, text, text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.list_customer_parcels(subject uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    person_id bigint;
BEGIN
    SELECT l.person_id INTO person_id FROM identity.identity_links l WHERE l.provider_subject = subject;
    IF person_id IS NULL THEN
        RETURN NULL;
    END IF;
    RETURN coalesce((
        SELECT jsonb_agg(logistics.parcel_json(p) ORDER BY p.id DESC)
        FROM logistics.parcel_requests p
        WHERE p.customer_person_id = person_id
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.list_customer_parcels(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION logistics.list_customer_parcels(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.cancel_customer_parcel(subject uuid, target_id bigint, expected_revision bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    person_id bigint;
    existing logistics.parcel_requests;
BEGIN
    SELECT l.person_id INTO person_id FROM identity.identity_links l WHERE l.provider_subject = subject;
    IF person_id IS NULL THEN
        RETURN NULL;
    END IF;
    SELECT * INTO existing FROM logistics.parcel_requests WHERE id = target_id AND customer_person_id = person_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF existing.revision <> expected_revision THEN
        RAISE EXCEPTION 'parcel revision conflict' USING ERRCODE = '40001';
    END IF;
    IF existing.status NOT IN ('requested', 'quoted') THEN
        RAISE EXCEPTION 'parcel cannot be cancelled in current state' USING ERRCODE = '22023';
    END IF;
    UPDATE logistics.parcel_requests
    SET status = 'cancelled',
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE id = target_id
    RETURNING * INTO existing;
    RETURN logistics.parcel_json(existing);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.cancel_customer_parcel(uuid, bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION logistics.cancel_customer_parcel(uuid, bigint, bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.operator_list_parcels()
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT coalesce(jsonb_agg(logistics.parcel_json(p) ORDER BY p.id DESC), '[]'::jsonb)
    FROM logistics.parcel_requests p;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.operator_list_parcels() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION logistics.operator_list_parcels() TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.operator_update_parcel(
    target_id bigint,
    expected_revision bigint,
    next_status text,
    q_minor bigint,
    q_currency text,
    note text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    existing logistics.parcel_requests;
    norm_currency text := CASE WHEN q_currency IS NOT NULL AND btrim(q_currency) <> '' THEN upper(btrim(q_currency)) ELSE NULL END;
    norm_note text := btrim(coalesce(note, ''));
BEGIN
    IF next_status IS NULL OR next_status NOT IN ('quoted', 'accepted', 'in_transit', 'delivered', 'cancelled') THEN
        RAISE EXCEPTION 'invalid parcel status' USING ERRCODE = '22023';
    END IF;
    IF char_length(norm_note) > 240 OR norm_note ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid operator note' USING ERRCODE = '22023';
    END IF;
    IF next_status = 'quoted' AND (q_minor IS NULL OR q_minor < 0 OR norm_currency IS NULL OR norm_currency !~ '^[A-Z]{3}$') THEN
        RAISE EXCEPTION 'quote amount and currency required' USING ERRCODE = '22023';
    END IF;
    IF (q_minor IS NULL) <> (norm_currency IS NULL) THEN
        RAISE EXCEPTION 'quote amount and currency must both be provided' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO existing FROM logistics.parcel_requests WHERE id = target_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF existing.revision <> expected_revision THEN
        RAISE EXCEPTION 'parcel revision conflict' USING ERRCODE = '40001';
    END IF;
    UPDATE logistics.parcel_requests
    SET status = next_status,
        quote_minor = coalesce(q_minor, existing.quote_minor),
        quote_currency = coalesce(norm_currency, existing.quote_currency),
        operator_note = norm_note,
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE id = target_id
    RETURNING * INTO existing;
    RETURN logistics.parcel_json(existing);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.operator_update_parcel(bigint, bigint, text, bigint, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION logistics.operator_update_parcel(bigint, bigint, text, bigint, text, text) TO scope_runtime;

-- +goose Down
-- Forward recovery preserves parcel history.
