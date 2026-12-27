-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION identity.register_person(subject uuid) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    existing_person bigint;
    new_id bigint;
BEGIN
    IF subject IS NULL THEN RETURN 0; END IF;
    SELECT person_id INTO existing_person FROM identity.identity_links WHERE provider_subject = subject;
    IF FOUND THEN RETURN existing_person; END IF;
    IF EXISTS (SELECT FROM identity.retired_subjects WHERE provider_subject = subject) THEN
        RETURN 0;
    END IF;

    new_id := nextval('identity.person_id_seq'::regclass);
    INSERT INTO identity.people (id) VALUES (new_id);
    INSERT INTO identity.identity_links (provider_subject, person_id)
    VALUES (subject, new_id)
    ON CONFLICT (provider_subject) DO NOTHING;

    SELECT person_id INTO existing_person FROM identity.identity_links WHERE provider_subject = subject;
    IF existing_person IS DISTINCT FROM new_id THEN
        DELETE FROM identity.people WHERE id = new_id;
    END IF;
    RETURN COALESCE(existing_person, 0);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.register_person(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.register_person(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION identity.remember_retired_subject() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    INSERT INTO identity.retired_subjects(provider_subject)
    VALUES (OLD.provider_subject) ON CONFLICT DO NOTHING;
    RETURN OLD;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.remember_retired_subject() FROM PUBLIC;

CREATE VIEW identity.account_profiles AS
 SELECT l.provider_subject,
    l.person_id,
    COALESCE(m.state, 'none'::text) AS merchant_state,
        CASE
            WHEN (c.person_id IS NULL) THEN 'none'::text
            WHEN c.active THEN 'active'::text
            WHEN c.application_pending THEN 'pending'::text
            ELSE 'inactive'::text
        END AS captain_state,
    (EXISTS ( SELECT 1
           FROM operators.operators o
          WHERE ((o.person_id = l.person_id) AND (o.state = 'active'::text)))) AS is_operator
   FROM ((identity.identity_links l
     LEFT JOIN merchants.merchants m ON ((m.person_id = l.person_id)))
     LEFT JOIN fulfillment.captains c ON ((c.person_id = l.person_id)));
GRANT SELECT ON TABLE identity.account_profiles TO scope_runtime;
