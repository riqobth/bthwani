-- +goose Up
SET LOCAL check_function_bodies = off;

CREATE TABLE promotions.loyalty_accounts (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    program_scope text NOT NULL,
    store_id bigint,
    person_id bigint NOT NULL,
    points_balance bigint DEFAULT 0 NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT loyalty_accounts_scope_check CHECK ((program_scope = ANY (ARRAY['platform'::text, 'store'::text]))),
    CONSTRAINT loyalty_accounts_store_scope_check CHECK ((((program_scope = 'platform'::text) AND (store_id IS NULL)) OR ((program_scope = 'store'::text) AND (store_id IS NOT NULL) AND (store_id > 0)))),
    CONSTRAINT loyalty_accounts_person_id_check CHECK ((person_id > 0)),
    CONSTRAINT loyalty_accounts_points_balance_check CHECK ((points_balance >= 0)),
    CONSTRAINT loyalty_accounts_revision_check CHECK ((revision >= 1))
);

CREATE UNIQUE INDEX loyalty_accounts_scope_store_person_key
    ON promotions.loyalty_accounts (program_scope, (COALESCE(store_id, (0)::bigint)), person_id);

CREATE TABLE promotions.loyalty_entries (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    request_id uuid NOT NULL UNIQUE,
    account_id bigint NOT NULL REFERENCES promotions.loyalty_accounts(id),
    entry_kind text NOT NULL,
    points_delta bigint NOT NULL,
    funding_party text NOT NULL,
    order_id bigint,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT loyalty_entries_kind_check CHECK ((entry_kind = ANY (ARRAY['earn'::text, 'redeem'::text, 'reverse'::text]))),
    CONSTRAINT loyalty_entries_points_delta_nonzero_check CHECK ((points_delta <> 0)),
    CONSTRAINT loyalty_entries_kind_sign_check CHECK ((((entry_kind = 'earn'::text) AND (points_delta > 0)) OR ((entry_kind = 'redeem'::text) AND (points_delta < 0)) OR (entry_kind = 'reverse'::text))),
    CONSTRAINT loyalty_entries_funding_party_check CHECK ((funding_party = ANY (ARRAY['platform'::text, 'store'::text, 'shared'::text]))),
    CONSTRAINT loyalty_entries_order_id_check CHECK (((order_id IS NULL) OR (order_id > 0)))
);

CREATE INDEX loyalty_entries_account_created_idx
    ON promotions.loyalty_entries (account_id, created_at DESC, id DESC);

CREATE INDEX loyalty_entries_order_idx
    ON promotions.loyalty_entries (order_id)
    WHERE (order_id IS NOT NULL);

CREATE TABLE promotions.campaign_budget_pools (
    campaign_key text PRIMARY KEY,
    funding_party text NOT NULL,
    budget_limit_minor bigint NOT NULL,
    reserved_minor bigint DEFAULT 0 NOT NULL,
    currency text NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT campaign_budget_pools_key_check CHECK (((campaign_key = btrim(campaign_key)) AND (char_length(campaign_key) >= 1) AND (char_length(campaign_key) <= 128) AND (campaign_key !~ '[[:cntrl:]]'::text))),
    CONSTRAINT campaign_budget_pools_funding_party_check CHECK ((funding_party = ANY (ARRAY['platform'::text, 'store'::text, 'shared'::text]))),
    CONSTRAINT campaign_budget_pools_limit_check CHECK ((budget_limit_minor >= 0)),
    CONSTRAINT campaign_budget_pools_reserved_check CHECK (((reserved_minor >= 0) AND (reserved_minor <= budget_limit_minor))),
    CONSTRAINT campaign_budget_pools_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT campaign_budget_pools_revision_check CHECK ((revision >= 1))
);

CREATE TABLE promotions.campaign_budget_reservations (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    request_id uuid NOT NULL UNIQUE,
    campaign_key text NOT NULL REFERENCES promotions.campaign_budget_pools(campaign_key),
    order_id bigint NOT NULL,
    action text NOT NULL,
    amount_minor bigint NOT NULL,
    funding_party text NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT campaign_budget_reservations_order_id_check CHECK ((order_id > 0)),
    CONSTRAINT campaign_budget_reservations_action_check CHECK ((action = ANY (ARRAY['reserve'::text, 'release'::text]))),
    CONSTRAINT campaign_budget_reservations_amount_check CHECK ((amount_minor > 0)),
    CONSTRAINT campaign_budget_reservations_funding_party_check CHECK ((funding_party = ANY (ARRAY['platform'::text, 'store'::text, 'shared'::text])))
);

CREATE INDEX campaign_budget_reservations_campaign_order_idx
    ON promotions.campaign_budget_reservations (campaign_key, order_id, id DESC);

-- +goose StatementBegin
CREATE FUNCTION promotions.keep_loyalty_evidence() RETURNS trigger
    LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
    RAISE EXCEPTION 'loyalty evidence is immutable' USING ERRCODE = '55000';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.keep_loyalty_evidence() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.loyalty_account_json(a promotions.loyalty_accounts) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'id', a.id,
        'programScope', a.program_scope,
        'storeId', a.store_id,
        'personId', a.person_id,
        'pointsBalance', a.points_balance,
        'revision', a.revision,
        'createdAt', a.created_at,
        'updatedAt', a.updated_at
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.loyalty_account_json(a promotions.loyalty_accounts) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.loyalty_entry_json(e promotions.loyalty_entries) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'id', e.id,
        'requestId', e.request_id,
        'accountId', e.account_id,
        'entryKind', e.entry_kind,
        'pointsDelta', e.points_delta,
        'fundingParty', e.funding_party,
        'orderId', e.order_id,
        'createdAt', e.created_at
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.loyalty_entry_json(e promotions.loyalty_entries) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.campaign_budget_pool_json(p promotions.campaign_budget_pools) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'campaignKey', p.campaign_key,
        'fundingParty', p.funding_party,
        'budgetLimitMinor', p.budget_limit_minor,
        'reservedMinor', p.reserved_minor,
        'currency', p.currency,
        'revision', p.revision,
        'createdAt', p.created_at,
        'updatedAt', p.updated_at
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.campaign_budget_pool_json(p promotions.campaign_budget_pools) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.campaign_budget_reservation_json(r promotions.campaign_budget_reservations) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'id', r.id,
        'requestId', r.request_id,
        'campaignKey', r.campaign_key,
        'orderId', r.order_id,
        'action', r.action,
        'amountMinor', r.amount_minor,
        'fundingParty', r.funding_party,
        'createdAt', r.created_at
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.campaign_budget_reservation_json(r promotions.campaign_budget_reservations) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.read_loyalty_account(p_scope text, p_store_id bigint, p_person_id bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    a promotions.loyalty_accounts;
BEGIN
    IF p_scope NOT IN ('platform', 'store')
       OR p_person_id IS NULL OR p_person_id <= 0
       OR (p_scope = 'platform' AND p_store_id IS NOT NULL)
       OR (p_scope = 'store' AND (p_store_id IS NULL OR p_store_id <= 0)) THEN
        RAISE EXCEPTION 'invalid loyalty account query' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO a
    FROM promotions.loyalty_accounts
    WHERE program_scope = p_scope
      AND COALESCE(store_id, 0) = COALESCE(p_store_id, 0)
      AND person_id = p_person_id;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    RETURN promotions.loyalty_account_json(a);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.read_loyalty_account(p_scope text, p_store_id bigint, p_person_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.read_loyalty_account(p_scope text, p_store_id bigint, p_person_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.earn_loyalty_points(req_id uuid, p_scope text, p_store_id bigint, p_person_id bigint, p_points bigint, p_funding_party text, p_order_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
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
        RAISE EXCEPTION 'invalid loyalty earn request' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO e FROM promotions.loyalty_entries WHERE request_id = req_id;
    IF FOUND THEN
        SELECT * INTO a FROM promotions.loyalty_accounts WHERE id = e.account_id;
        IF e.entry_kind <> 'earn'
           OR e.points_delta <> p_points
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

    INSERT INTO promotions.loyalty_accounts (program_scope, store_id, person_id)
    VALUES (p_scope, p_store_id, p_person_id)
    ON CONFLICT (program_scope, (COALESCE(store_id, (0)::bigint)), person_id) DO NOTHING;

    SELECT * INTO a
    FROM promotions.loyalty_accounts
    WHERE program_scope = p_scope
      AND COALESCE(store_id, 0) = COALESCE(p_store_id, 0)
      AND person_id = p_person_id
    FOR UPDATE;

    INSERT INTO promotions.loyalty_entries (request_id, account_id, entry_kind, points_delta, funding_party, order_id)
    VALUES (req_id, a.id, 'earn', p_points, p_funding_party, p_order_id)
    RETURNING * INTO e;

    UPDATE promotions.loyalty_accounts
    SET points_balance = points_balance + p_points,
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
REVOKE ALL ON FUNCTION promotions.earn_loyalty_points(req_id uuid, p_scope text, p_store_id bigint, p_person_id bigint, p_points bigint, p_funding_party text, p_order_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.earn_loyalty_points(req_id uuid, p_scope text, p_store_id bigint, p_person_id bigint, p_points bigint, p_funding_party text, p_order_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.redeem_loyalty_points(req_id uuid, p_scope text, p_store_id bigint, p_person_id bigint, p_points bigint, p_funding_party text, p_order_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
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
REVOKE ALL ON FUNCTION promotions.redeem_loyalty_points(req_id uuid, p_scope text, p_store_id bigint, p_person_id bigint, p_points bigint, p_funding_party text, p_order_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.redeem_loyalty_points(req_id uuid, p_scope text, p_store_id bigint, p_person_id bigint, p_points bigint, p_funding_party text, p_order_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.reverse_loyalty_points(req_id uuid, p_scope text, p_store_id bigint, p_person_id bigint, p_points_delta bigint, p_funding_party text, p_order_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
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
       OR p_points_delta IS NULL OR p_points_delta = 0
       OR p_funding_party NOT IN ('platform', 'store', 'shared')
       OR (p_order_id IS NOT NULL AND p_order_id <= 0) THEN
        RAISE EXCEPTION 'invalid loyalty reverse request' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO e FROM promotions.loyalty_entries WHERE request_id = req_id;
    IF FOUND THEN
        SELECT * INTO a FROM promotions.loyalty_accounts WHERE id = e.account_id;
        IF e.entry_kind <> 'reverse'
           OR e.points_delta <> p_points_delta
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
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF a.points_balance + p_points_delta < 0 THEN
        RAISE EXCEPTION 'insufficient loyalty points for reversal' USING ERRCODE = '40001';
    END IF;

    INSERT INTO promotions.loyalty_entries (request_id, account_id, entry_kind, points_delta, funding_party, order_id)
    VALUES (req_id, a.id, 'reverse', p_points_delta, p_funding_party, p_order_id)
    RETURNING * INTO e;

    UPDATE promotions.loyalty_accounts
    SET points_balance = points_balance + p_points_delta,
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
REVOKE ALL ON FUNCTION promotions.reverse_loyalty_points(req_id uuid, p_scope text, p_store_id bigint, p_person_id bigint, p_points_delta bigint, p_funding_party text, p_order_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.reverse_loyalty_points(req_id uuid, p_scope text, p_store_id bigint, p_person_id bigint, p_points_delta bigint, p_funding_party text, p_order_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.reserve_campaign_budget(req_id uuid, p_campaign_key text, p_order_id bigint, p_amount_minor bigint, p_funding_party text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    norm_key text;
    p promotions.campaign_budget_pools;
    r promotions.campaign_budget_reservations;
BEGIN
    norm_key := btrim(coalesce(p_campaign_key, ''));
    IF req_id IS NULL OR req_id = '00000000-0000-0000-0000-000000000000'::uuid
       OR char_length(norm_key) NOT BETWEEN 1 AND 128
       OR norm_key ~ '[[:cntrl:]]'
       OR p_order_id IS NULL OR p_order_id <= 0
       OR p_amount_minor IS NULL OR p_amount_minor <= 0
       OR p_funding_party NOT IN ('platform', 'store', 'shared') THEN
        RAISE EXCEPTION 'invalid campaign budget reserve request' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO r FROM promotions.campaign_budget_reservations WHERE request_id = req_id;
    IF FOUND THEN
        SELECT * INTO p FROM promotions.campaign_budget_pools WHERE campaign_key = r.campaign_key;
        IF r.action <> 'reserve'
           OR r.campaign_key <> norm_key
           OR r.order_id <> p_order_id
           OR r.amount_minor <> p_amount_minor
           OR r.funding_party <> p_funding_party THEN
            RAISE EXCEPTION 'campaign budget request_id conflict' USING ERRCODE = '40001';
        END IF;
        RETURN jsonb_build_object(
            'pool', promotions.campaign_budget_pool_json(p),
            'reservation', promotions.campaign_budget_reservation_json(r),
            'replayed', true
        );
    END IF;

    SELECT * INTO p
    FROM promotions.campaign_budget_pools
    WHERE campaign_key = norm_key
    FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF p.funding_party <> p_funding_party THEN
        RAISE EXCEPTION 'campaign budget funding party mismatch' USING ERRCODE = '22023';
    END IF;
    IF p.reserved_minor + p_amount_minor > p.budget_limit_minor THEN
        RAISE EXCEPTION 'campaign budget exhausted' USING ERRCODE = '40001';
    END IF;

    INSERT INTO promotions.campaign_budget_reservations (request_id, campaign_key, order_id, action, amount_minor, funding_party)
    VALUES (req_id, norm_key, p_order_id, 'reserve', p_amount_minor, p_funding_party)
    RETURNING * INTO r;

    UPDATE promotions.campaign_budget_pools
    SET reserved_minor = reserved_minor + p_amount_minor,
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE campaign_key = norm_key
    RETURNING * INTO p;

    RETURN jsonb_build_object(
        'pool', promotions.campaign_budget_pool_json(p),
        'reservation', promotions.campaign_budget_reservation_json(r),
        'replayed', false
    );
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.reserve_campaign_budget(req_id uuid, p_campaign_key text, p_order_id bigint, p_amount_minor bigint, p_funding_party text) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.reserve_campaign_budget(req_id uuid, p_campaign_key text, p_order_id bigint, p_amount_minor bigint, p_funding_party text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.release_campaign_budget(req_id uuid, p_campaign_key text, p_order_id bigint, p_amount_minor bigint, p_funding_party text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    norm_key text;
    p promotions.campaign_budget_pools;
    r promotions.campaign_budget_reservations;
BEGIN
    norm_key := btrim(coalesce(p_campaign_key, ''));
    IF req_id IS NULL OR req_id = '00000000-0000-0000-0000-000000000000'::uuid
       OR char_length(norm_key) NOT BETWEEN 1 AND 128
       OR norm_key ~ '[[:cntrl:]]'
       OR p_order_id IS NULL OR p_order_id <= 0
       OR p_amount_minor IS NULL OR p_amount_minor <= 0
       OR p_funding_party NOT IN ('platform', 'store', 'shared') THEN
        RAISE EXCEPTION 'invalid campaign budget release request' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO r FROM promotions.campaign_budget_reservations WHERE request_id = req_id;
    IF FOUND THEN
        SELECT * INTO p FROM promotions.campaign_budget_pools WHERE campaign_key = r.campaign_key;
        IF r.action <> 'release'
           OR r.campaign_key <> norm_key
           OR r.order_id <> p_order_id
           OR r.amount_minor <> p_amount_minor
           OR r.funding_party <> p_funding_party THEN
            RAISE EXCEPTION 'campaign budget request_id conflict' USING ERRCODE = '40001';
        END IF;
        RETURN jsonb_build_object(
            'pool', promotions.campaign_budget_pool_json(p),
            'reservation', promotions.campaign_budget_reservation_json(r),
            'replayed', true
        );
    END IF;

    SELECT * INTO p
    FROM promotions.campaign_budget_pools
    WHERE campaign_key = norm_key
    FOR UPDATE;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    IF p.funding_party <> p_funding_party THEN
        RAISE EXCEPTION 'campaign budget funding party mismatch' USING ERRCODE = '22023';
    END IF;
    IF p.reserved_minor < p_amount_minor THEN
        RAISE EXCEPTION 'campaign budget release exceeds reserved' USING ERRCODE = '40001';
    END IF;

    INSERT INTO promotions.campaign_budget_reservations (request_id, campaign_key, order_id, action, amount_minor, funding_party)
    VALUES (req_id, norm_key, p_order_id, 'release', p_amount_minor, p_funding_party)
    RETURNING * INTO r;

    UPDATE promotions.campaign_budget_pools
    SET reserved_minor = reserved_minor - p_amount_minor,
        revision = revision + 1,
        updated_at = clock_timestamp()
    WHERE campaign_key = norm_key
    RETURNING * INTO p;

    RETURN jsonb_build_object(
        'pool', promotions.campaign_budget_pool_json(p),
        'reservation', promotions.campaign_budget_reservation_json(r),
        'replayed', false
    );
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.release_campaign_budget(req_id uuid, p_campaign_key text, p_order_id bigint, p_amount_minor bigint, p_funding_party text) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.release_campaign_budget(req_id uuid, p_campaign_key text, p_order_id bigint, p_amount_minor bigint, p_funding_party text) TO scope_runtime;
