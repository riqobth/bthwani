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

    PERFORM fulfillment.admit_captain(actor_person);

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
BEGIN
    SELECT person_id INTO actor_person
    FROM identity.identity_links
    WHERE provider_subject = subject
    FOR SHARE;
    IF NOT FOUND THEN RETURN 0; END IF;

    RETURN merchants.admit_merchant(actor_person);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.apply_merchant(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.apply_merchant(subject uuid) TO scope_runtime;
