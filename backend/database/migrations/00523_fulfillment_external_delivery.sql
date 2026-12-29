-- +goose Up
-- Merchant external delivery requests (GitHub Issues #55, #54, #23).
-- Allows a Store to request a standalone BTHWANI delivery fee quote and dispatch
-- for an order completed outside BTHWANI.
-- STRICT INVARIANT: No goods_value_minor column, no Commerce sale creation,
-- and no inventory stock mutation.

CREATE TABLE fulfillment.external_delivery_requests (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    request_id uuid NOT NULL UNIQUE CHECK (request_id <> '00000000-0000-0000-0000-000000000000'::uuid),
    store_id bigint NOT NULL REFERENCES merchants.stores(id) CHECK (store_id >= 1 AND store_id <= 9007199254740991),
    merchant_person_id bigint NOT NULL REFERENCES identity.people(id),
    pickup_store_name text NOT NULL CHECK (
        char_length(pickup_store_name) BETWEEN 1 AND 120
        AND pickup_store_name = btrim(pickup_store_name)
        AND pickup_store_name !~ '[[:cntrl:]]'
    ),
    pickup_city text NOT NULL CHECK (
        char_length(pickup_city) BETWEEN 1 AND 80
        AND pickup_city = btrim(pickup_city)
        AND pickup_city !~ '[[:cntrl:]]'
    ),
    pickup_address text NOT NULL CHECK (
        char_length(pickup_address) BETWEEN 1 AND 240
        AND pickup_address = btrim(pickup_address)
        AND pickup_address !~ '[[:cntrl:]]'
    ),
    recipient_name text NOT NULL CHECK (
        char_length(recipient_name) BETWEEN 1 AND 120
        AND recipient_name = btrim(recipient_name)
        AND recipient_name !~ '[[:cntrl:]]'
    ),
    recipient_phone text NOT NULL CHECK (
        char_length(recipient_phone) BETWEEN 6 AND 32
        AND recipient_phone = btrim(recipient_phone)
        AND recipient_phone !~ '[[:cntrl:]]'
    ),
    dropoff_address text NOT NULL CHECK (
        char_length(dropoff_address) BETWEEN 1 AND 240
        AND dropoff_address = btrim(dropoff_address)
        AND dropoff_address !~ '[[:cntrl:]]'
    ),
    dropoff_lat double precision CHECK (dropoff_lat IS NULL OR (dropoff_lat BETWEEN -90 AND 90)),
    dropoff_lng double precision CHECK (dropoff_lng IS NULL OR (dropoff_lng BETWEEN -180 AND 180)),
    distance_meters integer NOT NULL CHECK (distance_meters BETWEEN 0 AND 200000),
    quoted_fee_minor bigint NOT NULL CHECK (quoted_fee_minor BETWEEN 0 AND 9007199254740991),
    currency text NOT NULL DEFAULT 'YER' CHECK (currency ~ '^[A-Z]{3}$'),
    state text NOT NULL DEFAULT 'quoted' CHECK (state IN ('quoted', 'confirmed', 'cancelled')),
    revision bigint NOT NULL DEFAULT 1 CHECK (revision >= 1),
    consent_confirmed boolean NOT NULL DEFAULT false,
    consent_confirmed_at timestamptz,
    cancel_reason text CHECK (
        cancel_reason IS NULL OR (
            char_length(cancel_reason) BETWEEN 1 AND 240
            AND cancel_reason = btrim(cancel_reason)
            AND cancel_reason !~ '[[:cntrl:]]'
        )
    ),
    created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    CONSTRAINT external_delivery_requests_coords_pair_check CHECK ((dropoff_lat IS NULL) = (dropoff_lng IS NULL)),
    CONSTRAINT external_delivery_requests_consent_check CHECK (
        state <> 'confirmed' OR (consent_confirmed = true AND consent_confirmed_at IS NOT NULL)
    )
);

CREATE INDEX external_delivery_requests_store_idx
    ON fulfillment.external_delivery_requests (store_id, created_at DESC, id DESC);

CREATE TABLE fulfillment.external_delivery_events (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    delivery_request_id bigint NOT NULL REFERENCES fulfillment.external_delivery_requests(id),
    actor_person_id bigint NOT NULL REFERENCES identity.people(id),
    event_type text NOT NULL CHECK (event_type IN ('quoted', 'confirmed', 'cancelled')),
    revision bigint NOT NULL CHECK (revision >= 1),
    detail jsonb NOT NULL DEFAULT '{}'::jsonb,
    created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    UNIQUE (delivery_request_id, revision)
);

CREATE INDEX external_delivery_events_request_idx
    ON fulfillment.external_delivery_events (delivery_request_id, revision ASC);

-- +goose StatementBegin
CREATE FUNCTION fulfillment.keep_external_delivery_evidence() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    RAISE EXCEPTION 'External delivery evidence is immutable' USING ERRCODE = '55000';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.keep_external_delivery_evidence() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.external_delivery_actor(subject uuid, target_store bigint) RETURNS bigint
    LANGUAGE plpgsql VOLATILE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    owner_person bigint;
BEGIN
    IF subject IS NULL OR target_store IS NULL OR target_store < 1 OR target_store > 9007199254740991 THEN
        RETURN NULL;
    END IF;
    SELECT l.person_id INTO actor
    FROM identity.identity_links l
    WHERE l.provider_subject = subject
    FOR SHARE OF l;
    IF actor IS NULL THEN
        RETURN NULL;
    END IF;
    SELECT m.person_id INTO owner_person
    FROM merchants.store_owners so
    JOIN merchants.merchants m ON m.id = so.merchant_id
    WHERE so.store_id = target_store AND m.state = 'active'
    FOR SHARE OF so, m;
    IF owner_person IS DISTINCT FROM actor THEN
        RETURN NULL;
    END IF;
    IF NOT EXISTS (
        SELECT 1
        FROM identity.store_access_grants g
        WHERE g.store_id = target_store AND g.person_id = actor AND g.revoked_at IS NULL
    ) THEN
        RETURN NULL;
    END IF;
    RETURN actor;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.external_delivery_actor(subject uuid, target_store bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.external_delivery_json(r fulfillment.external_delivery_requests) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'id', r.id,
        'requestId', r.request_id,
        'storeId', r.store_id,
        'merchantPersonId', r.merchant_person_id,
        'pickupStoreName', r.pickup_store_name,
        'pickupCity', r.pickup_city,
        'pickupAddress', r.pickup_address,
        'recipientName', r.recipient_name,
        'recipientPhone', r.recipient_phone,
        'dropoffAddress', r.dropoff_address,
        'dropoffLat', r.dropoff_lat,
        'dropoffLng', r.dropoff_lng,
        'distanceMeters', r.distance_meters,
        'quotedFeeMinor', r.quoted_fee_minor,
        'currency', r.currency,
        'state', r.state,
        'revision', r.revision,
        'consentConfirmed', r.consent_confirmed,
        'consentConfirmedAt', r.consent_confirmed_at,
        'cancelReason', r.cancel_reason,
        'createdAt', r.created_at,
        'updatedAt', r.updated_at
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.external_delivery_json(r fulfillment.external_delivery_requests) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.quote_external_delivery(subject uuid, p_request_id uuid, p_store_id bigint, p_pickup_store_name text, p_pickup_city text, p_pickup_address text, p_recipient_name text, p_recipient_phone text, p_dropoff_address text, p_dropoff_lat double precision, p_dropoff_lng double precision, p_distance_meters integer, p_currency text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    store_name text;
    v_pickup_store_name text := btrim(coalesce(p_pickup_store_name, ''));
    v_pickup_city text := btrim(coalesce(p_pickup_city, ''));
    v_pickup_address text := btrim(coalesce(p_pickup_address, ''));
    v_recipient_name text := btrim(coalesce(p_recipient_name, ''));
    v_recipient_phone text := btrim(coalesce(p_recipient_phone, ''));
    v_dropoff_address text := btrim(coalesce(p_dropoff_address, ''));
    v_currency text := upper(btrim(coalesce(p_currency, 'YER')));
    v_quoted_fee_minor bigint;
    existing fulfillment.external_delivery_requests%ROWTYPE;
    created fulfillment.external_delivery_requests%ROWTYPE;
BEGIN
    IF p_request_id IS NULL OR p_request_id = '00000000-0000-0000-0000-000000000000'::uuid
       OR p_store_id IS NULL OR p_store_id < 1 OR p_store_id > 9007199254740991
       OR p_distance_meters IS NULL OR p_distance_meters < 0 OR p_distance_meters > 200000
       OR ((p_dropoff_lat IS NULL) <> (p_dropoff_lng IS NULL))
       OR (p_dropoff_lat IS NOT NULL AND (p_dropoff_lat < -90 OR p_dropoff_lat > 90))
       OR (p_dropoff_lng IS NOT NULL AND (p_dropoff_lng < -180 OR p_dropoff_lng > 180))
       OR v_currency !~ '^[A-Z]{3}$'
       OR char_length(v_pickup_city) NOT BETWEEN 1 AND 80 OR v_pickup_city ~ '[[:cntrl:]]'
       OR char_length(v_pickup_address) NOT BETWEEN 1 AND 240 OR v_pickup_address ~ '[[:cntrl:]]'
       OR char_length(v_recipient_name) NOT BETWEEN 1 AND 120 OR v_recipient_name ~ '[[:cntrl:]]'
       OR char_length(v_recipient_phone) NOT BETWEEN 6 AND 32 OR v_recipient_phone ~ '[[:cntrl:]]'
       OR char_length(v_dropoff_address) NOT BETWEEN 1 AND 240 OR v_dropoff_address ~ '[[:cntrl:]]' THEN
        RETURN '400'::jsonb;
    END IF;

    actor := fulfillment.external_delivery_actor(subject, p_store_id);
    IF actor IS NULL THEN
        RETURN '403'::jsonb;
    END IF;

    IF v_pickup_store_name = '' THEN
        SELECT btrim(s.name) INTO store_name
        FROM merchants.stores s
        WHERE s.id = p_store_id;
        IF NOT FOUND OR store_name IS NULL OR store_name = '' THEN
            RETURN '404'::jsonb;
        END IF;
        v_pickup_store_name := store_name;
    END IF;

    IF char_length(v_pickup_store_name) NOT BETWEEN 1 AND 120 OR v_pickup_store_name ~ '[[:cntrl:]]' THEN
        RETURN '400'::jsonb;
    END IF;

    PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment.external_delivery:' || p_request_id::text, 0));

    SELECT * INTO existing
    FROM fulfillment.external_delivery_requests
    WHERE request_id = p_request_id;
    IF FOUND THEN
        IF (
            existing.store_id,
            existing.merchant_person_id,
            existing.pickup_store_name,
            existing.pickup_city,
            existing.pickup_address,
            existing.recipient_name,
            existing.recipient_phone,
            existing.dropoff_address,
            existing.dropoff_lat,
            existing.dropoff_lng,
            existing.distance_meters,
            existing.currency
        ) IS DISTINCT FROM (
            p_store_id,
            actor,
            v_pickup_store_name,
            v_pickup_city,
            v_pickup_address,
            v_recipient_name,
            v_recipient_phone,
            v_dropoff_address,
            p_dropoff_lat,
            p_dropoff_lng,
            p_distance_meters,
            v_currency
        ) THEN
            RETURN '409'::jsonb;
        END IF;
        RETURN fulfillment.external_delivery_json(existing);
    END IF;

    -- Deterministic distance-based fee quote: base 500 minor units + 100 minor units per started km.
    v_quoted_fee_minor := 500 + (ceil(p_distance_meters::numeric / 1000.0)::bigint * 100);

    INSERT INTO fulfillment.external_delivery_requests (
        request_id, store_id, merchant_person_id,
        pickup_store_name, pickup_city, pickup_address,
        recipient_name, recipient_phone, dropoff_address,
        dropoff_lat, dropoff_lng, distance_meters,
        quoted_fee_minor, currency, state, revision
    ) VALUES (
        p_request_id, p_store_id, actor,
        v_pickup_store_name, v_pickup_city, v_pickup_address,
        v_recipient_name, v_recipient_phone, v_dropoff_address,
        p_dropoff_lat, p_dropoff_lng, p_distance_meters,
        v_quoted_fee_minor, v_currency, 'quoted', 1
    )
    RETURNING * INTO created;

    INSERT INTO fulfillment.external_delivery_events (
        delivery_request_id, actor_person_id, event_type, revision, detail
    ) VALUES (
        created.id, actor, 'quoted', 1,
        jsonb_build_object(
            'distanceMeters', created.distance_meters,
            'quotedFeeMinor', created.quoted_fee_minor,
            'currency', created.currency
        )
    );

    RETURN fulfillment.external_delivery_json(created);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.quote_external_delivery(subject uuid, p_request_id uuid, p_store_id bigint, p_pickup_store_name text, p_pickup_city text, p_pickup_address text, p_recipient_name text, p_recipient_phone text, p_dropoff_address text, p_dropoff_lat double precision, p_dropoff_lng double precision, p_distance_meters integer, p_currency text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.quote_external_delivery(subject uuid, p_request_id uuid, p_store_id bigint, p_pickup_store_name text, p_pickup_city text, p_pickup_address text, p_recipient_name text, p_recipient_phone text, p_dropoff_address text, p_dropoff_lat double precision, p_dropoff_lng double precision, p_distance_meters integer, p_currency text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.confirm_external_delivery(subject uuid, p_id bigint, p_store_id bigint, p_expected_revision bigint, p_consent_confirmed boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    r fulfillment.external_delivery_requests%ROWTYPE;
    now_ts timestamptz := clock_timestamp();
BEGIN
    IF p_id IS NULL OR p_id < 1 OR p_id > 9007199254740991
       OR p_store_id IS NULL OR p_store_id < 1 OR p_store_id > 9007199254740991
       OR p_expected_revision IS NULL OR p_expected_revision < 1
       OR p_consent_confirmed IS DISTINCT FROM true THEN
        RETURN '400'::jsonb;
    END IF;

    actor := fulfillment.external_delivery_actor(subject, p_store_id);
    IF actor IS NULL THEN
        RETURN '403'::jsonb;
    END IF;

    SELECT * INTO r
    FROM fulfillment.external_delivery_requests
    WHERE id = p_id AND store_id = p_store_id
    FOR UPDATE;
    IF NOT FOUND THEN
        RETURN '404'::jsonb;
    END IF;

    IF r.revision <> p_expected_revision OR r.state <> 'quoted' THEN
        RETURN '409'::jsonb;
    END IF;

    UPDATE fulfillment.external_delivery_requests
    SET state = 'confirmed',
        consent_confirmed = true,
        consent_confirmed_at = now_ts,
        revision = revision + 1,
        updated_at = now_ts
    WHERE id = r.id
    RETURNING * INTO r;

    INSERT INTO fulfillment.external_delivery_events (
        delivery_request_id, actor_person_id, event_type, revision, detail
    ) VALUES (
        r.id, actor, 'confirmed', r.revision,
        jsonb_build_object(
            'consentConfirmed', true,
            'quotedFeeMinor', r.quoted_fee_minor,
            'currency', r.currency
        )
    );

    RETURN fulfillment.external_delivery_json(r);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.confirm_external_delivery(subject uuid, p_id bigint, p_store_id bigint, p_expected_revision bigint, p_consent_confirmed boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.confirm_external_delivery(subject uuid, p_id bigint, p_store_id bigint, p_expected_revision bigint, p_consent_confirmed boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.cancel_external_delivery(subject uuid, p_id bigint, p_store_id bigint, p_expected_revision bigint, p_reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    v_reason text := NULLIF(btrim(coalesce(p_reason, '')), '');
    r fulfillment.external_delivery_requests%ROWTYPE;
    now_ts timestamptz := clock_timestamp();
BEGIN
    IF p_id IS NULL OR p_id < 1 OR p_id > 9007199254740991
       OR p_store_id IS NULL OR p_store_id < 1 OR p_store_id > 9007199254740991
       OR p_expected_revision IS NULL OR p_expected_revision < 1
       OR (v_reason IS NOT NULL AND (char_length(v_reason) > 240 OR v_reason ~ '[[:cntrl:]]')) THEN
        RETURN '400'::jsonb;
    END IF;

    actor := fulfillment.external_delivery_actor(subject, p_store_id);
    IF actor IS NULL THEN
        RETURN '403'::jsonb;
    END IF;

    SELECT * INTO r
    FROM fulfillment.external_delivery_requests
    WHERE id = p_id AND store_id = p_store_id
    FOR UPDATE;
    IF NOT FOUND THEN
        RETURN '404'::jsonb;
    END IF;

    IF r.revision <> p_expected_revision OR r.state NOT IN ('quoted', 'confirmed') THEN
        RETURN '409'::jsonb;
    END IF;

    UPDATE fulfillment.external_delivery_requests
    SET state = 'cancelled',
        cancel_reason = v_reason,
        revision = revision + 1,
        updated_at = now_ts
    WHERE id = r.id
    RETURNING * INTO r;

    INSERT INTO fulfillment.external_delivery_events (
        delivery_request_id, actor_person_id, event_type, revision, detail
    ) VALUES (
        r.id, actor, 'cancelled', r.revision,
        CASE WHEN v_reason IS NOT NULL
            THEN jsonb_build_object('reason', v_reason)
            ELSE '{}'::jsonb
        END
    );

    RETURN fulfillment.external_delivery_json(r);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.cancel_external_delivery(subject uuid, p_id bigint, p_store_id bigint, p_expected_revision bigint, p_reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.cancel_external_delivery(subject uuid, p_id bigint, p_store_id bigint, p_expected_revision bigint, p_reason text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.read_external_delivery(subject uuid, p_id bigint, p_store_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    r fulfillment.external_delivery_requests%ROWTYPE;
BEGIN
    IF p_id IS NULL OR p_id < 1 OR p_id > 9007199254740991
       OR p_store_id IS NULL OR p_store_id < 1 OR p_store_id > 9007199254740991 THEN
        RETURN '400'::jsonb;
    END IF;

    actor := fulfillment.external_delivery_actor(subject, p_store_id);
    IF actor IS NULL THEN
        RETURN '403'::jsonb;
    END IF;

    SELECT * INTO r
    FROM fulfillment.external_delivery_requests
    WHERE id = p_id AND store_id = p_store_id;
    IF NOT FOUND THEN
        RETURN '404'::jsonb;
    END IF;

    RETURN fulfillment.external_delivery_json(r);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.read_external_delivery(subject uuid, p_id bigint, p_store_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.read_external_delivery(subject uuid, p_id bigint, p_store_id bigint) TO scope_runtime;

-- +goose Down
DROP FUNCTION IF EXISTS fulfillment.read_external_delivery(uuid, bigint, bigint);
DROP FUNCTION IF EXISTS fulfillment.cancel_external_delivery(uuid, bigint, bigint, bigint, text);
DROP FUNCTION IF EXISTS fulfillment.confirm_external_delivery(uuid, bigint, bigint, bigint, boolean);
DROP FUNCTION IF EXISTS fulfillment.quote_external_delivery(uuid, uuid, bigint, text, text, text, text, text, text, double precision, double precision, integer, text);
DROP FUNCTION IF EXISTS fulfillment.external_delivery_json(fulfillment.external_delivery_requests);
DROP FUNCTION IF EXISTS fulfillment.external_delivery_actor(uuid, bigint);
DROP FUNCTION IF EXISTS fulfillment.keep_external_delivery_evidence();
DROP TABLE IF EXISTS fulfillment.external_delivery_events;
DROP TABLE IF EXISTS fulfillment.external_delivery_requests;
