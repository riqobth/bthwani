-- +goose Up
DROP FUNCTION promotions.read_loyalty_account(text, bigint, bigint);
DROP FUNCTION promotions.redeem_loyalty_points(uuid, text, bigint, bigint, bigint, text, bigint);

-- +goose StatementBegin
CREATE FUNCTION promotions.apply_loyalty_redemption(req_id uuid, p_scope text, p_store_id bigint, p_person_id bigint, p_points bigint, p_funding_party text, p_order_id bigint) RETURNS jsonb
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    a promotions.loyalty_accounts;
    e promotions.loyalty_entries;
BEGIN
    IF req_id IS NULL OR req_id = '00000000-0000-0000-0000-000000000000'::uuid
       OR p_scope NOT IN ('platform', 'store')
       OR (p_scope = 'platform' AND p_store_id IS NOT NULL)
       OR (p_scope = 'store' AND (p_store_id IS NULL OR p_store_id <= 0))
       OR p_person_id IS NULL OR p_person_id <= 0
       OR p_points IS NULL OR p_points <= 0
       OR p_funding_party NOT IN ('platform', 'store', 'shared')
       OR (p_order_id IS NOT NULL AND p_order_id <= 0) THEN
        RAISE EXCEPTION 'invalid loyalty redeem request' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO e FROM promotions.loyalty_entries WHERE request_id = req_id;
    IF FOUND THEN
        SELECT * INTO a FROM promotions.loyalty_accounts WHERE id = e.account_id;
        IF e.entry_kind <> 'redeem'
           OR e.points_delta <> -p_points
           OR e.funding_party <> p_funding_party
           OR e.order_id IS DISTINCT FROM p_order_id
           OR a.program_scope <> p_scope
           OR a.store_id IS DISTINCT FROM p_store_id
           OR a.person_id <> p_person_id THEN
            RAISE EXCEPTION 'loyalty request_id conflict' USING ERRCODE = '40001';
        END IF;
        RETURN jsonb_build_object(
            'account', promotions.loyalty_account_json(a),
            'entry', promotions.loyalty_entry_json(e),
            'replayed', true
        );
    END IF;

    SELECT * INTO a
    FROM promotions.loyalty_accounts
    WHERE program_scope = p_scope
      AND COALESCE(store_id, 0) = COALESCE(p_store_id, 0)
      AND person_id = p_person_id
    FOR UPDATE;
    IF NOT FOUND OR a.points_balance < p_points THEN
        RAISE EXCEPTION 'insufficient loyalty points' USING ERRCODE = '40001';
    END IF;

    INSERT INTO promotions.loyalty_entries (request_id, account_id, entry_kind, points_delta, funding_party, order_id)
    VALUES (req_id, a.id, 'redeem', -p_points, p_funding_party, p_order_id)
    RETURNING * INTO e;

    UPDATE promotions.loyalty_accounts
    SET points_balance = points_balance - p_points,
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE id = a.id
    RETURNING * INTO a;

    RETURN jsonb_build_object(
        'account', promotions.loyalty_account_json(a),
        'entry', promotions.loyalty_entry_json(e),
        'replayed', false
    );
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.apply_loyalty_redemption(req_id uuid, p_scope text, p_store_id bigint, p_person_id bigint, p_points bigint, p_funding_party text, p_order_id bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.require_loyalty_person(subject uuid, expected_person bigint) RETURNS bigint
    LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
DECLARE
    actor bigint;
BEGIN
    SELECT l.person_id INTO actor
    FROM identity.identity_links l
    WHERE l.provider_subject = subject
    FOR SHARE OF l;
    IF NOT FOUND OR (expected_person IS NOT NULL AND actor <> expected_person) THEN
        RAISE EXCEPTION 'loyalty account access denied' USING ERRCODE = '42501';
    END IF;
    RETURN actor;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.require_loyalty_person(subject uuid, expected_person bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.read_loyalty_account(subject uuid, p_scope text, p_store_id bigint, expected_person bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
    actor bigint;
    account promotions.loyalty_accounts;
BEGIN
    IF p_scope IS NULL OR p_scope NOT IN ('platform', 'store')
       OR (p_scope = 'platform' AND p_store_id IS NOT NULL)
       OR (p_scope = 'store' AND (p_store_id IS NULL OR p_store_id <= 0)) THEN
        RAISE EXCEPTION 'invalid loyalty account query' USING ERRCODE = '22023';
    END IF;
    actor := promotions.require_loyalty_person(subject, expected_person);
    SELECT * INTO account
    FROM promotions.loyalty_accounts
    WHERE program_scope = p_scope
      AND COALESCE(store_id, 0) = COALESCE(p_store_id, 0)
      AND person_id = actor;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'loyalty account not found' USING ERRCODE = 'P0002';
    END IF;
    RETURN promotions.loyalty_account_json(account);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.read_loyalty_account(subject uuid, p_scope text, p_store_id bigint, expected_person bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.read_loyalty_account(subject uuid, p_scope text, p_store_id bigint, expected_person bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.redeem_loyalty_points(subject uuid, req_id uuid, p_scope text, p_store_id bigint, expected_person bigint, p_points bigint, p_funding_party text, p_order_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
    actor bigint;
BEGIN
    IF p_scope IS NULL OR expected_person IS NULL THEN
        RAISE EXCEPTION 'invalid loyalty redeem request' USING ERRCODE = '22023';
    END IF;
    actor := promotions.require_loyalty_person(subject, expected_person);
    IF p_order_id IS NOT NULL AND NOT EXISTS (
        SELECT 1
        FROM commerce.orders o
        WHERE o.id = p_order_id
          AND o.customer_person_id = actor
          AND (p_scope <> 'store' OR o.store_id = p_store_id)
    ) THEN
        RAISE EXCEPTION 'loyalty order access denied' USING ERRCODE = '42501';
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('promotions:loyalty-redeem:' || req_id::text, 0));
    RETURN promotions.apply_loyalty_redemption(req_id, p_scope, p_store_id, actor, p_points, p_funding_party, p_order_id);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.redeem_loyalty_points(subject uuid, req_id uuid, p_scope text, p_store_id bigint, expected_person bigint, p_points bigint, p_funding_party text, p_order_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.redeem_loyalty_points(subject uuid, req_id uuid, p_scope text, p_store_id bigint, expected_person bigint, p_points bigint, p_funding_party text, p_order_id bigint) TO scope_runtime;
