-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION identity.apply_captain(subject uuid) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor_person bigint;
BEGIN
    SELECT person_id INTO actor_person
    FROM identity.identity_links
    WHERE provider_subject = subject
    FOR SHARE;
    IF NOT FOUND THEN RETURN 0; END IF;

    INSERT INTO fulfillment.captains (person_id, active, available_until, application_pending)
    VALUES (actor_person, false, NULL, true)
    ON CONFLICT (person_id) DO NOTHING;

    RETURN actor_person;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.apply_captain(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.apply_captain(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION identity.apply_merchant(subject uuid) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor_person bigint;
    result_id bigint;
BEGIN
    SELECT person_id INTO actor_person
    FROM identity.identity_links
    WHERE provider_subject = subject
    FOR SHARE;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT m.id INTO result_id FROM merchants.merchants m WHERE m.person_id = actor_person;
    IF FOUND THEN RETURN result_id; END IF;

    INSERT INTO merchants.merchants (id, person_id, state)
    VALUES (nextval('merchants.merchant_id_seq'::regclass), actor_person, 'pending')
    ON CONFLICT (person_id) DO NOTHING;

    SELECT m.id INTO result_id FROM merchants.merchants m WHERE m.person_id = actor_person;
    RETURN result_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.apply_merchant(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.apply_merchant(subject uuid) TO scope_runtime;
