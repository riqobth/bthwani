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

-- +goose StatementBegin
CREATE FUNCTION identity.grant_store_staff(subject uuid, target_store bigint, staff_person_id bigint, staff_role text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    owner_person bigint;
    row_out identity.store_staff_grants;
BEGIN
    owner_person := identity.store_owner_person_id(subject, target_store);
    IF owner_person IS NULL THEN
        RETURN NULL;
    END IF;
    IF staff_role IS NULL OR staff_role NOT IN ('manager', 'orders', 'catalog') THEN
        RAISE EXCEPTION 'invalid staff role' USING ERRCODE = '22023';
    END IF;
    IF staff_person_id IS NULL OR staff_person_id <= 0 OR staff_person_id = owner_person THEN
        RAISE EXCEPTION 'invalid staff person' USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM identity.people p WHERE p.id = staff_person_id) THEN
        RAISE EXCEPTION 'staff person not found' USING ERRCODE = '22023';
    END IF;
    INSERT INTO identity.store_staff_grants (store_id, person_id, role, granted_by)
    VALUES (target_store, staff_person_id, staff_role, owner_person)
    ON CONFLICT (store_id, person_id) DO UPDATE
    SET role = EXCLUDED.role,
        granted_by = EXCLUDED.granted_by,
        revoked_at = NULL,
        revision = identity.store_staff_grants.revision + 1,
        updated_at = clock_timestamp()
    RETURNING * INTO row_out;
    RETURN identity.store_staff_json(row_out);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.grant_store_staff(subject uuid, target_store bigint, staff_person_id bigint, staff_role text) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.grant_store_staff(subject uuid, target_store bigint, staff_person_id bigint, staff_role text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION identity.list_store_staff(subject uuid, target_store bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
    IF identity.store_owner_person_id(subject, target_store) IS NULL THEN
        RETURN NULL;
    END IF;
    RETURN coalesce((
        SELECT jsonb_agg(identity.store_staff_json(g) ORDER BY g.revoked_at IS NOT NULL, g.person_id ASC)
        FROM identity.store_staff_grants g
        WHERE g.store_id = target_store
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.list_store_staff(subject uuid, target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.list_store_staff(subject uuid, target_store bigint) TO scope_runtime;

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

-- +goose StatementBegin
CREATE FUNCTION identity.revoke_store_staff(subject uuid, target_store bigint, staff_person_id bigint, expected_revision bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    current_row identity.store_staff_grants;
BEGIN
    IF identity.store_owner_person_id(subject, target_store) IS NULL THEN
        RETURN NULL;
    END IF;
    SELECT * INTO current_row
    FROM identity.store_staff_grants g
    WHERE g.store_id = target_store AND g.person_id = staff_person_id
    FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF current_row.revision <> expected_revision THEN
        RAISE EXCEPTION 'staff grant revision conflict' USING ERRCODE = '40001';
    END IF;
    UPDATE identity.store_staff_grants
    SET revoked_at = coalesce(revoked_at, clock_timestamp()),
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE store_id = target_store AND person_id = staff_person_id
    RETURNING * INTO current_row;
    RETURN identity.store_staff_json(current_row);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.revoke_store_staff(subject uuid, target_store bigint, staff_person_id bigint, expected_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.revoke_store_staff(subject uuid, target_store bigint, staff_person_id bigint, expected_revision bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION identity.store_owner_person_id(subject uuid, target_store bigint) RETURNS bigint
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT m.person_id
    FROM merchants.store_owners so
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id
    JOIN identity.store_access_grants g ON g.person_id = m.person_id AND g.store_id = so.store_id AND g.revoked_at IS NULL
    WHERE so.store_id = target_store AND l.provider_subject = subject
    LIMIT 1;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.store_owner_person_id(subject uuid, target_store bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION identity.store_staff_json(g identity.store_staff_grants) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'storeId', g.store_id,
        'personId', g.person_id,
        'role', g.role,
        'active', (g.revoked_at IS NULL),
        'grantedBy', g.granted_by,
        'revision', g.revision,
        'createdAt', g.created_at,
        'updatedAt', g.updated_at,
        'revokedAt', g.revoked_at
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.store_staff_json(g identity.store_staff_grants) FROM PUBLIC;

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
