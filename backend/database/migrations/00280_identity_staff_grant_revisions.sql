-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION identity.lock_store_owner(subject uuid, target_store bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE owner_person bigint;
BEGIN
    -- Lock the authority for the duration of the grant command.
    SELECT m.person_id INTO owner_person
    FROM merchants.store_owners so
    JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id AND l.provider_subject=subject
    JOIN identity.store_access_grants g ON g.store_id=so.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
    WHERE so.store_id=target_store
    FOR SHARE OF so,m,l,g;
    RETURN owner_person;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.lock_store_owner(subject uuid, target_store bigint) FROM PUBLIC;

DROP FUNCTION identity.grant_store_staff(uuid,bigint,bigint,text);

-- +goose StatementBegin
CREATE FUNCTION identity.grant_store_staff(subject uuid, target_store bigint, staff_person_id bigint, staff_role text, expected_revision bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    owner_person bigint;
    row_out identity.store_staff_grants;
BEGIN
    owner_person:=identity.lock_store_owner(subject,target_store);
    IF owner_person IS NULL THEN RETURN NULL; END IF;
    IF staff_role IS NULL OR staff_role NOT IN ('manager','orders','catalog') OR
       staff_person_id IS NULL OR staff_person_id<=0 OR staff_person_id=owner_person OR
       expected_revision IS NULL OR expected_revision<0 OR expected_revision>9007199254740991 OR
       NOT EXISTS (SELECT FROM identity.people WHERE id=staff_person_id) THEN
        RAISE EXCEPTION 'invalid staff grant' USING ERRCODE='22023';
    END IF;
    IF expected_revision=0 THEN
        INSERT INTO identity.store_staff_grants(store_id,person_id,role,granted_by)
        VALUES(target_store,staff_person_id,staff_role,owner_person)
        ON CONFLICT (store_id,person_id) DO NOTHING
        RETURNING * INTO row_out;
        IF NOT FOUND THEN RAISE EXCEPTION 'staff grant revision conflict' USING ERRCODE='40001'; END IF;
    ELSE
        SELECT * INTO row_out FROM identity.store_staff_grants
        WHERE store_id=target_store AND person_id=staff_person_id FOR UPDATE;
        IF NOT FOUND OR row_out.revision IS DISTINCT FROM expected_revision OR row_out.revision>=9007199254740991 THEN
            RAISE EXCEPTION 'staff grant revision conflict' USING ERRCODE='40001';
        END IF;
        UPDATE identity.store_staff_grants
        SET role=staff_role,granted_by=owner_person,revoked_at=NULL,
            revision=revision+1,updated_at=clock_timestamp()
        WHERE store_id=target_store AND person_id=staff_person_id
        RETURNING * INTO row_out;
    END IF;
    RETURN identity.store_staff_json(row_out);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.grant_store_staff(subject uuid, target_store bigint, staff_person_id bigint, staff_role text, expected_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.grant_store_staff(subject uuid, target_store bigint, staff_person_id bigint, staff_role text, expected_revision bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION identity.revoke_store_staff(subject uuid, target_store bigint, staff_person_id bigint, expected_revision bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE current_row identity.store_staff_grants;
BEGIN
    IF identity.lock_store_owner(subject,target_store) IS NULL THEN RETURN NULL; END IF;
    IF expected_revision IS NULL OR expected_revision<1 OR expected_revision>9007199254740991 THEN
        RAISE EXCEPTION 'invalid staff grant revision' USING ERRCODE='22023';
    END IF;
    SELECT * INTO current_row FROM identity.store_staff_grants
    WHERE store_id=target_store AND person_id=staff_person_id FOR UPDATE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF current_row.revision IS DISTINCT FROM expected_revision OR current_row.revision>=9007199254740991 THEN
        RAISE EXCEPTION 'staff grant revision conflict' USING ERRCODE='40001';
    END IF;
    IF current_row.revoked_at IS NULL THEN
        UPDATE identity.store_staff_grants
        SET revoked_at=clock_timestamp(),revision=revision+1,updated_at=clock_timestamp()
        WHERE store_id=target_store AND person_id=staff_person_id
        RETURNING * INTO current_row;
    END IF;
    RETURN identity.store_staff_json(current_row);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.revoke_store_staff(subject uuid, target_store bigint, staff_person_id bigint, expected_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.revoke_store_staff(subject uuid, target_store bigint, staff_person_id bigint, expected_revision bigint) TO scope_runtime;
