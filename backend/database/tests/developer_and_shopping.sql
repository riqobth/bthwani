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

    -- Migration 00292 write operations: create/revoke credential + webhook grant separation.
    PERFORM developer.create_credential(op_sub, 'tenant-b', 'btw_12345678', repeat('b', 64), ARRAY['orders:read'], NULL);
    PERFORM developer.revoke_credential(op_sub, (SELECT id FROM developer.api_credentials WHERE key_prefix = 'btw_12345678'), 1);

    -- Stale revision revoke must conflict with PT409.
    denied := false;
    BEGIN
        PERFORM developer.revoke_credential(op_sub, (SELECT id FROM developer.api_credentials WHERE key_prefix = 'btw_12345678'), 1);
    EXCEPTION WHEN SQLSTATE 'PT409' THEN
        denied := true;
    END;
    IF NOT denied THEN
        RAISE EXCEPTION 'expected stale revoke_credential rejected with PT409';
    END IF;

    -- credentials_manage does NOT grant webhooks_manage.
    denied := false;
    BEGIN
        PERFORM developer.create_webhook_endpoint(op_sub, 'tenant-a', 'https://hooks.example.com/events', ARRAY['order.completed'], repeat('c', 64));
    EXCEPTION WHEN insufficient_privilege THEN
        denied := true;
    END;
    IF NOT denied THEN
        RAISE EXCEPTION 'expected webhooks_manage denied to credentials-only operator';
    END IF;

    -- Grant webhooks_manage independently and confirm write succeeds.
    INSERT INTO developer.grants(person_id, capability, granted_by) VALUES (9101, 'webhooks_manage', 9101);
    PERFORM developer.create_webhook_endpoint(op_sub, 'tenant-a', 'https://hooks.example.com/events', ARRAY['order.completed'], repeat('c', 64));

    -- Shopping create/cancel with ownership & revision fencing.
    req_id := shopping.create_request(cust_sub, 'https://store.example/item/2', 'color:blue', 1);
    denied := false;
    BEGIN
        PERFORM shopping.cancel_request(other_sub, req_id, 1);
    EXCEPTION WHEN SQLSTATE 'PT409' THEN
        denied := true;
    END;
    IF NOT denied THEN
        RAISE EXCEPTION 'expected foreign customer cancel rejected';
    END IF;
    PERFORM shopping.cancel_request(cust_sub, req_id, 1);

    -- Migration 00293 full global shopping lifecycle:
    -- draft -> quoted -> accepted -> purchase_unknown -> purchased -> received_hub -> grouped_assigned.
    INSERT INTO shopping.grants(person_id, capability, granted_by) VALUES
        (9101, 'sourcing_manage', 9101),
        (9101, 'hub_receive', 9101),
        (9101, 'group_assign', 9101);

    req_id := shopping.create_request(cust_sub, 'https://store.example/item/3', 'size:L', 1);
    PERFORM shopping.issue_quote_with_estimate(op_sub, req_id, 1, 1, 'USD', 5000, 1200, 400, 300,
        now() + interval '1 day', now() + interval '7 days');
    PERFORM shopping.accept_quote(cust_sub, req_id, 2, 1);
    PERFORM shopping.record_purchase_outcome(op_sub, req_id, 3, gen_random_uuid(), 'unknown', NULL, 'timeout');

    -- Cannot assign local group before hub receipt.
    denied := false;
    BEGIN
        PERFORM shopping.assign_local_group(op_sub, req_id, 4, 'GRP-1', 9104);
    EXCEPTION WHEN SQLSTATE 'PT409' THEN
        denied := true;
    END;
    IF NOT denied THEN
        RAISE EXCEPTION 'expected assign_local_group rejected before hub receipt';
    END IF;

    PERFORM shopping.record_purchase_outcome(op_sub, req_id, 4, gen_random_uuid(), 'confirmed', 'SYNTH-PO-91', NULL);
    PERFORM shopping.record_hub_receipt(op_sub, req_id, 5, 'sealed box');
    PERFORM shopping.assign_local_group(op_sub, req_id, 6, 'GRP-1', 9104);
END;
$$;
