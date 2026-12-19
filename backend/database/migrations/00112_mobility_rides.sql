-- +goose Up
CREATE SCHEMA mobility;
REVOKE ALL ON SCHEMA mobility FROM PUBLIC;
GRANT USAGE ON SCHEMA mobility TO scope_runtime;

CREATE TABLE mobility.rides (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    customer_person_id bigint NOT NULL REFERENCES identity.people(id),
    captain_person_id bigint REFERENCES fulfillment.captains(person_id),
    pickup_area_id bigint NOT NULL,
    pickup_address text NOT NULL CHECK (pickup_address = btrim(pickup_address) AND char_length(pickup_address) BETWEEN 1 AND 240 AND pickup_address !~ '[[:cntrl:]]'),
    dropoff_area_id bigint NOT NULL,
    dropoff_address text NOT NULL CHECK (dropoff_address = btrim(dropoff_address) AND char_length(dropoff_address) BETWEEN 1 AND 240 AND dropoff_address !~ '[[:cntrl:]]'),
    vehicle_class text NOT NULL CHECK (vehicle_class IN ('economy', 'comfort', 'motorcycle')),
    status text NOT NULL DEFAULT 'requested' CHECK (status IN ('requested', 'assigned', 'arrived', 'in_progress', 'completed', 'cancelled')),
    fare_minor bigint CHECK (fare_minor IS NULL OR fare_minor >= 0),
    fare_currency text CHECK (fare_currency IS NULL OR fare_currency ~ '^[A-Z]{3}$'),
    revision bigint NOT NULL DEFAULT 1 CHECK (revision >= 1),
    created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    CHECK ((fare_minor IS NULL) = (fare_currency IS NULL)),
    CHECK ((status = 'requested' AND captain_person_id IS NULL) OR (status IN ('assigned', 'arrived', 'in_progress', 'completed') AND captain_person_id IS NOT NULL) OR status = 'cancelled')
);
CREATE INDEX rides_customer_idx ON mobility.rides(customer_person_id, id DESC);
CREATE INDEX rides_captain_idx ON mobility.rides(captain_person_id, id DESC) WHERE captain_person_id IS NOT NULL;
REVOKE ALL ON ALL TABLES IN SCHEMA mobility FROM PUBLIC, scope_runtime;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA mobility FROM PUBLIC, scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION mobility.ride_json(r mobility.rides)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path = pg_catalog AS $$
    SELECT jsonb_build_object(
        'id', r.id,
        'customerPersonId', r.customer_person_id,
        'captainPersonId', r.captain_person_id,
        'pickupAreaId', r.pickup_area_id,
        'pickupAddress', r.pickup_address,
        'dropoffAreaId', r.dropoff_area_id,
        'dropoffAddress', r.dropoff_address,
        'vehicleClass', r.vehicle_class,
        'status', r.status,
        'fareMinor', r.fare_minor,
        'fareCurrency', r.fare_currency,
        'revision', r.revision,
        'createdAt', r.created_at,
        'updatedAt', r.updated_at
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.ride_json(mobility.rides) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION mobility.request_ride(
    subject uuid,
    p_area bigint,
    p_addr text,
    d_area bigint,
    d_addr text,
    v_class text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    person_id bigint;
    norm_p text := btrim(coalesce(p_addr, ''));
    norm_d text := btrim(coalesce(d_addr, ''));
    row_out mobility.rides;
BEGIN
    SELECT l.person_id INTO person_id FROM identity.identity_links l WHERE l.provider_subject = subject;
    IF person_id IS NULL THEN
        RETURN NULL;
    END IF;
    IF p_area IS NULL OR p_area <= 0 OR d_area IS NULL OR d_area <= 0 THEN
        RAISE EXCEPTION 'invalid service area' USING ERRCODE = '22023';
    END IF;
    IF v_class IS NULL OR v_class NOT IN ('economy', 'comfort', 'motorcycle') THEN
        RAISE EXCEPTION 'invalid vehicle class' USING ERRCODE = '22023';
    END IF;
    IF char_length(norm_p) NOT BETWEEN 1 AND 240 OR norm_p ~ '[[:cntrl:]]'
       OR char_length(norm_d) NOT BETWEEN 1 AND 240 OR norm_d ~ '[[:cntrl:]]' THEN
        RAISE EXCEPTION 'invalid ride address' USING ERRCODE = '22023';
    END IF;
    INSERT INTO mobility.rides (customer_person_id, pickup_area_id, pickup_address, dropoff_area_id, dropoff_address, vehicle_class)
    VALUES (person_id, p_area, norm_p, d_area, norm_d, v_class)
    RETURNING * INTO row_out;
    RETURN mobility.ride_json(row_out);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.request_ride(uuid, bigint, text, bigint, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION mobility.request_ride(uuid, bigint, text, bigint, text, text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION mobility.list_customer_rides(subject uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    person_id bigint;
BEGIN
    SELECT l.person_id INTO person_id FROM identity.identity_links l WHERE l.provider_subject = subject;
    IF person_id IS NULL THEN
        RETURN NULL;
    END IF;
    RETURN coalesce((
        SELECT jsonb_agg(mobility.ride_json(r) ORDER BY r.id DESC)
        FROM mobility.rides r
        WHERE r.customer_person_id = person_id
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.list_customer_rides(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION mobility.list_customer_rides(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION mobility.cancel_customer_ride(subject uuid, target_id bigint, expected_revision bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    person_id bigint;
    existing mobility.rides;
BEGIN
    SELECT l.person_id INTO person_id FROM identity.identity_links l WHERE l.provider_subject = subject;
    IF person_id IS NULL THEN
        RETURN NULL;
    END IF;
    SELECT * INTO existing FROM mobility.rides WHERE id = target_id AND customer_person_id = person_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF existing.revision <> expected_revision THEN
        RAISE EXCEPTION 'ride revision conflict' USING ERRCODE = '40001';
    END IF;
    IF existing.status NOT IN ('requested', 'assigned') THEN
        RAISE EXCEPTION 'ride cannot be cancelled' USING ERRCODE = '22023';
    END IF;
    UPDATE mobility.rides
    SET status = 'cancelled', revision = revision + 1, updated_at = clock_timestamp()
    WHERE id = target_id
    RETURNING * INTO existing;
    RETURN mobility.ride_json(existing);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.cancel_customer_ride(uuid, bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION mobility.cancel_customer_ride(uuid, bigint, bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION mobility.captain_list_rides(subject uuid)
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
        SELECT jsonb_agg(mobility.ride_json(r) ORDER BY r.id DESC)
        FROM mobility.rides r
        WHERE r.status = 'requested' OR r.captain_person_id = cap_id
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.captain_list_rides(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION mobility.captain_list_rides(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION mobility.captain_transition_ride(subject uuid, target_id bigint, expected_revision bigint, action text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    cap_id bigint;
    existing mobility.rides;
BEGIN
    SELECT c.person_id INTO cap_id
    FROM identity.identity_links l
    JOIN fulfillment.captains c ON c.person_id = l.person_id AND c.active
    WHERE l.provider_subject = subject;
    IF cap_id IS NULL THEN
        RETURN NULL;
    END IF;
    SELECT * INTO existing FROM mobility.rides WHERE id = target_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF existing.revision <> expected_revision THEN
        RAISE EXCEPTION 'ride revision conflict' USING ERRCODE = '40001';
    END IF;
    IF action = 'accept' AND existing.status = 'requested' THEN
        UPDATE mobility.rides
        SET status = 'assigned', captain_person_id = cap_id, revision = revision + 1, updated_at = clock_timestamp()
        WHERE id = target_id RETURNING * INTO existing;
    ELSIF action = 'arrive' AND existing.status = 'assigned' AND existing.captain_person_id = cap_id THEN
        UPDATE mobility.rides
        SET status = 'arrived', revision = revision + 1, updated_at = clock_timestamp()
        WHERE id = target_id RETURNING * INTO existing;
    ELSIF action = 'start' AND existing.status = 'arrived' AND existing.captain_person_id = cap_id THEN
        UPDATE mobility.rides
        SET status = 'in_progress', revision = revision + 1, updated_at = clock_timestamp()
        WHERE id = target_id RETURNING * INTO existing;
    ELSIF action = 'complete' AND existing.status = 'in_progress' AND existing.captain_person_id = cap_id THEN
        UPDATE mobility.rides
        SET status = 'completed', revision = revision + 1, updated_at = clock_timestamp()
        WHERE id = target_id RETURNING * INTO existing;
    ELSE
        RAISE EXCEPTION 'invalid ride transition' USING ERRCODE = '22023';
    END IF;
    RETURN mobility.ride_json(existing);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.captain_transition_ride(uuid, bigint, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION mobility.captain_transition_ride(uuid, bigint, bigint, text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION mobility.operator_list_rides()
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT coalesce(jsonb_agg(mobility.ride_json(r) ORDER BY r.id DESC), '[]'::jsonb)
    FROM mobility.rides r;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION mobility.operator_list_rides() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION mobility.operator_list_rides() TO scope_runtime;

-- +goose Down
-- Forward recovery preserves ride history.
