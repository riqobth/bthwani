-- +goose Up
CREATE TABLE identity.store_staff_grants (
    store_id bigint NOT NULL REFERENCES merchants.stores(id),
    person_id bigint NOT NULL REFERENCES identity.people(id),
    role text NOT NULL CHECK (role IN ('manager', 'orders', 'catalog')),
    granted_by bigint NOT NULL REFERENCES identity.people(id),
    revoked_at timestamptz,
    revision bigint NOT NULL DEFAULT 1 CHECK (revision >= 1),
    created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (store_id, person_id)
);
CREATE INDEX store_staff_grants_person_idx ON identity.store_staff_grants(person_id, store_id);
REVOKE ALL ON TABLE identity.store_staff_grants FROM PUBLIC, scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION identity.store_owner_person_id(subject uuid, target_store bigint)
RETURNS bigint LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT m.person_id
    FROM merchants.store_owners so
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id
    JOIN identity.store_access_grants g ON g.person_id = m.person_id AND g.store_id = so.store_id AND g.revoked_at IS NULL
    WHERE so.store_id = target_store AND l.provider_subject = subject
    LIMIT 1;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.store_owner_person_id(uuid, bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION identity.store_staff_json(g identity.store_staff_grants)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path = pg_catalog AS $$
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
REVOKE ALL ON FUNCTION identity.store_staff_json(identity.store_staff_grants) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION identity.list_store_staff(subject uuid, target_store bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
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
REVOKE ALL ON FUNCTION identity.list_store_staff(uuid, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION identity.list_store_staff(uuid, bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION identity.grant_store_staff(subject uuid, target_store bigint, staff_person_id bigint, staff_role text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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
REVOKE ALL ON FUNCTION identity.grant_store_staff(uuid, bigint, bigint, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION identity.grant_store_staff(uuid, bigint, bigint, text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION identity.revoke_store_staff(subject uuid, target_store bigint, staff_person_id bigint, expected_revision bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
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
REVOKE ALL ON FUNCTION identity.revoke_store_staff(uuid, bigint, bigint, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION identity.revoke_store_staff(uuid, bigint, bigint, bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION identity.store_staff_capabilities(subject uuid, target_store bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    caller_person bigint;
    staff_role text;
BEGIN
    IF identity.store_owner_person_id(subject, target_store) IS NOT NULL THEN
        RETURN jsonb_build_object('storeId', target_store, 'kind', 'owner', 'role', 'owner');
    END IF;
    SELECT l.person_id INTO caller_person FROM identity.identity_links l WHERE l.provider_subject = subject;
    IF caller_person IS NULL THEN
        RETURN NULL;
    END IF;
    SELECT g.role INTO staff_role
    FROM identity.store_staff_grants g
    WHERE g.store_id = target_store AND g.person_id = caller_person AND g.revoked_at IS NULL;
    IF staff_role IS NULL THEN
        RETURN NULL;
    END IF;
    RETURN jsonb_build_object('storeId', target_store, 'kind', 'staff', 'role', staff_role);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.store_staff_capabilities(uuid, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION identity.store_staff_capabilities(uuid, bigint) TO scope_runtime;

-- +goose Down
-- Forward recovery preserves staff grant audit history.
