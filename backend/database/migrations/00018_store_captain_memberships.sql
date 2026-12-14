-- +goose Up
CREATE VIEW fulfillment.store_captains AS
    SELECT l.provider_subject, ms.store_id, ms.person_id, ms.active, c.active AS captain_active
    FROM fulfillment.memberships ms
    JOIN fulfillment.captains c ON c.person_id = ms.person_id
    JOIN merchants.store_owners so ON so.store_id = ms.store_id
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
    JOIN scope_probe.identity_links l ON l.person_id = m.person_id
    JOIN scope_probe.grants g ON g.store_id = ms.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL;
GRANT SELECT ON fulfillment.store_captains TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.set_store_captain(subject uuid, target_store bigint, target_captain bigint, is_active boolean)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    owner_person bigint;
    cap_active boolean;
BEGIN
    IF is_active IS NULL THEN
        RETURN -3;
    END IF;

    SELECT m.person_id INTO owner_person
    FROM scope_probe.identity_links l
    JOIN merchants.merchants m ON m.person_id = l.person_id AND m.state = 'active'
    JOIN merchants.store_owners so ON so.merchant_id = m.id AND so.store_id = target_store
    JOIN scope_probe.grants g ON g.store_id = so.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
    WHERE l.provider_subject = subject
    FOR SHARE OF l, m, so, g;
    IF NOT FOUND THEN RETURN 0; END IF;

    IF target_captain = owner_person THEN
        RETURN -1;
    END IF;

    SELECT c.active INTO cap_active
    FROM fulfillment.captains c
    WHERE c.person_id = target_captain
    FOR KEY SHARE;
    IF NOT FOUND THEN RETURN -4; END IF;

    IF is_active AND NOT cap_active THEN
        RETURN -1;
    END IF;

    INSERT INTO fulfillment.memberships (person_id, store_id, active)
    VALUES (target_captain, target_store, is_active)
    ON CONFLICT (person_id, store_id) DO UPDATE
        SET active = EXCLUDED.active;
    RETURN target_captain;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.set_store_captain(uuid,bigint,bigint,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION fulfillment.set_store_captain(uuid,bigint,bigint,boolean) TO scope_runtime;
