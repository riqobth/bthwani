-- Verification for migrations 00290 (developer) and 00291 (shopping).

DO $$
DECLARE
    op_sub uuid := gen_random_uuid();
    plain_sub uuid := gen_random_uuid();
    cust_sub uuid := gen_random_uuid();
    other_sub uuid := gen_random_uuid();
    denied boolean := false;
    cnt integer;
    req_id bigint;
BEGIN
    INSERT INTO identity.people(id) VALUES (9101), (9102), (9103), (9104);
    INSERT INTO identity.identity_links(provider_subject, person_id) VALUES
        (op_sub, 9101), (plain_sub, 9102), (cust_sub, 9103), (other_sub, 9104);
    INSERT INTO operators.operators(id, person_id, state) VALUES
        (9101, 9101, 'active'), (9102, 9102, 'active');

    INSERT INTO developer.grants(person_id, capability, granted_by) VALUES
        (9101, 'credentials_manage', 9101),
        (9101, 'diagnostics_read', 9101);
    INSERT INTO developer.api_credentials(owner_scope, key_prefix, secret_hash, scopes, created_by)
    VALUES ('tenant-a', 'btw_abcdef12', repeat('a', 64), ARRAY['orders:read'], 9101);

    -- Authorized Operator reads hashed credential metadata (no secret column exposed).
    SELECT count(*) INTO cnt FROM developer.list_credentials(op_sub, 'tenant-a');
    IF cnt <> 1 THEN
        RAISE EXCEPTION 'expected 1 credential for granted operator, got %', cnt;
    END IF;

    -- Ordinary active Operator without developer grant is denied.
    BEGIN
        PERFORM * FROM developer.list_credentials(plain_sub, NULL);
    EXCEPTION WHEN insufficient_privilege THEN
        denied := true;
    END;
    IF NOT denied THEN
        RAISE EXCEPTION 'expected ordinary operator denied developer.list_credentials';
    END IF;

    -- Diagnostics grant is enforced independently.
    denied := false;
    BEGIN
        PERFORM * FROM developer.list_redacted_deliveries(plain_sub, NULL, NULL);
    EXCEPTION WHEN insufficient_privilege THEN
        denied := true;
    END;
    IF NOT denied THEN
        RAISE EXCEPTION 'expected ordinary operator denied developer.list_redacted_deliveries';
    END IF;

    -- Shopping request privacy: customer sees only own requests.
    INSERT INTO shopping.requests(customer_person_id, product_url, quantity)
    VALUES (9103, 'https://store.example/item/1', 2)
    RETURNING id INTO req_id;

    SELECT count(*) INTO cnt FROM shopping.list_customer_requests(cust_sub, NULL);
    IF cnt <> 1 THEN
        RAISE EXCEPTION 'expected owning customer to see 1 shopping request, got %', cnt;
    END IF;

    SELECT count(*) INTO cnt FROM shopping.list_customer_requests(other_sub, NULL);
    IF cnt <> 0 THEN
        RAISE EXCEPTION 'expected foreign customer to see 0 shopping requests, got %', cnt;
    END IF;

    -- State check prevents grouped_assigned without captain/group.
    denied := false;
    BEGIN
        UPDATE shopping.requests SET state = 'grouped_assigned' WHERE id = req_id;
    EXCEPTION WHEN check_violation THEN
        denied := true;
    END;
    IF NOT denied THEN
        RAISE EXCEPTION 'expected grouped_assigned without group/captain rejected';
    END IF;
END;
$$;
