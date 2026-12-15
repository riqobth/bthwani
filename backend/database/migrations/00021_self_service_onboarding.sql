-- +goose Up
CREATE SCHEMA identity;
GRANT USAGE ON SCHEMA identity TO scope_runtime;

-- Revocation is not a new enrollment opportunity. Keep the retired subject
-- separate from the live mapping; only an authorized recovery can relink it.
CREATE TABLE identity.retired_subjects (
    provider_subject uuid PRIMARY KEY,
    retired_at timestamptz NOT NULL DEFAULT now()
);

-- +goose StatementBegin
CREATE FUNCTION identity.remember_retired_subject() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
BEGIN
    INSERT INTO identity.retired_subjects(provider_subject)
    VALUES (OLD.provider_subject) ON CONFLICT DO NOTHING;
    RETURN OLD;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.remember_retired_subject() FROM PUBLIC;
CREATE TRIGGER remember_retired_subject AFTER DELETE ON scope_probe.identity_links
FOR EACH ROW EXECUTE FUNCTION identity.remember_retired_subject();

-- A new application and an inactive/suspended Captain are distinct states.
ALTER TABLE fulfillment.captains ADD COLUMN application_pending boolean NOT NULL DEFAULT false,
    ADD CONSTRAINT captain_pending_not_active CHECK (NOT (active AND application_pending));

CREATE SEQUENCE identity.person_id_seq START WITH 10000;
SELECT setval('identity.person_id_seq', GREATEST(COALESCE((SELECT MAX(id) FROM scope_probe.people), 0), 9999), true);

CREATE VIEW identity.account_profiles AS
    SELECT
        l.provider_subject,
        l.person_id,
        COALESCE(m.state, 'none')::text AS merchant_state,
        CASE
            WHEN c.person_id IS NULL THEN 'none'
            WHEN c.active THEN 'active'
            WHEN c.application_pending THEN 'pending'
            ELSE 'inactive'
        END::text AS captain_state,
        EXISTS (
            SELECT 1 FROM operators.operators o
            WHERE o.person_id = l.person_id AND o.state = 'active'
        ) AS is_operator
    FROM scope_probe.identity_links l
    LEFT JOIN merchants.merchants m ON m.person_id = l.person_id
    LEFT JOIN fulfillment.captains c ON c.person_id = l.person_id;
GRANT SELECT ON identity.account_profiles TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION identity.register_person(subject uuid)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    existing_person bigint;
    new_id bigint;
BEGIN
    IF subject IS NULL THEN RETURN 0; END IF;
    SELECT person_id INTO existing_person FROM scope_probe.identity_links WHERE provider_subject = subject;
    IF FOUND THEN RETURN existing_person; END IF;
    IF EXISTS (SELECT FROM identity.retired_subjects WHERE provider_subject = subject) THEN
        RETURN 0;
    END IF;

    new_id := nextval('identity.person_id_seq'::regclass);
    INSERT INTO scope_probe.people (id) VALUES (new_id);
    INSERT INTO scope_probe.identity_links (provider_subject, person_id)
    VALUES (subject, new_id)
    ON CONFLICT (provider_subject) DO NOTHING;

    SELECT person_id INTO existing_person FROM scope_probe.identity_links WHERE provider_subject = subject;
    IF existing_person IS DISTINCT FROM new_id THEN
        DELETE FROM scope_probe.people WHERE id = new_id;
    END IF;
    RETURN COALESCE(existing_person, 0);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.register_person(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION identity.register_person(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION identity.apply_merchant(subject uuid)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    actor_person bigint;
    result_id bigint;
BEGIN
    SELECT person_id INTO actor_person
    FROM scope_probe.identity_links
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
REVOKE ALL ON FUNCTION identity.apply_merchant(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION identity.apply_merchant(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION identity.apply_captain(subject uuid)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    actor_person bigint;
BEGIN
    SELECT person_id INTO actor_person
    FROM scope_probe.identity_links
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
REVOKE ALL ON FUNCTION identity.apply_captain(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION identity.apply_captain(uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION operators.set_captain_state(operator_subject uuid, target_person bigint, is_active boolean)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    op_id bigint;
BEGIN
    SELECT o.id INTO op_id
    FROM scope_probe.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id
    WHERE l.provider_subject = operator_subject AND o.state = 'active'
    FOR SHARE OF o, l;
    IF NOT FOUND THEN RETURN -2; END IF;

    IF is_active IS NULL THEN
        RETURN -3;
    END IF;

    PERFORM 1 FROM scope_probe.people WHERE id = target_person FOR KEY SHARE;
    IF NOT FOUND THEN RETURN 0; END IF;

    INSERT INTO fulfillment.captains (person_id, active, available_until)
    VALUES (target_person, is_active, NULL)
    ON CONFLICT (person_id) DO UPDATE
        SET active = EXCLUDED.active,
        application_pending = false,
            available_until = CASE WHEN EXCLUDED.active THEN fulfillment.captains.available_until ELSE NULL END;
    RETURN target_person;
END;
$$;
-- +goose StatementEnd
