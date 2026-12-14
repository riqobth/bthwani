-- +goose Up
CREATE SEQUENCE merchants.store_ids MINVALUE 1 MAXVALUE 9007199254740991;
CREATE TABLE merchants.store_drafts (
    store_id bigint PRIMARY KEY REFERENCES merchants.store_owners(store_id),
    request_id uuid NOT NULL UNIQUE,
    original_name text NOT NULL CHECK (char_length(original_name) BETWEEN 1 AND 100)
);

-- The runtime has no direct write privileges on ownership or grants.
-- Serialize creations per Merchant. Recheck the provider link and admission
-- in the same transaction that establishes the Store and its initial grant.
-- +goose StatementBegin
CREATE FUNCTION merchants.create_draft(subject uuid, request_key uuid, display_name text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    merchant bigint;
    person bigint;
    result bigint;
BEGIN
    SELECT m.id, m.person_id INTO merchant, person
    FROM scope_probe.identity_links AS l
    JOIN merchants.merchants AS m ON m.person_id = l.person_id
    WHERE l.provider_subject = subject AND m.state = 'active'
    FOR UPDATE OF m FOR SHARE OF l;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT d.store_id INTO result FROM merchants.store_drafts AS d
    JOIN merchants.store_owners AS o ON o.store_id = d.store_id
    JOIN scope_probe.grants AS g ON g.store_id = d.store_id
    WHERE d.request_id = request_key AND o.merchant_id = merchant
      AND g.person_id = person AND g.revoked_at IS NULL AND d.original_name = display_name
    FOR SHARE OF o, g;
    IF FOUND THEN RETURN result; END IF;
    IF EXISTS (SELECT FROM merchants.store_drafts WHERE request_id = request_key) THEN
        RETURN -1;
    END IF;

    -- Existing imported IDs can be sparse, including the maximum safe ID.
    LOOP
        INSERT INTO scope_probe.stores (id, name)
        VALUES (nextval('merchants.store_ids'), display_name)
        ON CONFLICT (id) DO NOTHING RETURNING id INTO result;
        EXIT WHEN FOUND;
    END LOOP;
    INSERT INTO merchants.store_owners VALUES (result, merchant);
    INSERT INTO merchants.store_drafts VALUES (result, request_key, display_name);
    INSERT INTO scope_probe.grants (store_id, person_id) VALUES (result, person);
    RETURN result;
EXCEPTION WHEN unique_violation THEN
    -- Concurrent use by a different Merchant rolls back all effects.
    RETURN -1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.create_draft(uuid, uuid, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION merchants.create_draft(uuid, uuid, text) TO scope_runtime;
