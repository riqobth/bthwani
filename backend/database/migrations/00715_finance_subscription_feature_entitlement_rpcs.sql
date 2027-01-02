-- +goose Up
-- Read and upsert RPCs for finance.subscription_feature_entitlements.
-- Operators may read and upsert any subscription's feature entitlements.
-- Store owners may read feature entitlements for their own store subscriptions only.

-- +goose StatementBegin
CREATE FUNCTION finance.subscription_feature_entitlement_json(e finance.subscription_feature_entitlements) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'featureCode', e.feature_code,
        'kind', e.kind,
        'available', e.available,
        'freeQuota', e.free_quota,
        'usedCount', e.used_count,
        'overageRateBps', e.overage_rate_bps,
        'overageUnitMinor', e.overage_unit_minor,
        'overageCurrency', e.overage_currency
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.subscription_feature_entitlement_json(e finance.subscription_feature_entitlements) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION finance.list_subscription_feature_entitlements(subject uuid, p_subscription_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    sub finance.service_subscriptions;
    is_operator boolean := false;
    is_owner boolean := false;
BEGIN
    IF p_subscription_id IS NULL OR p_subscription_id < 1 THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT EXISTS (
        SELECT 1
        FROM identity.identity_links l
        JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
        WHERE l.provider_subject = subject
    ) INTO is_operator;

    SELECT * INTO sub
    FROM finance.service_subscriptions
    WHERE id = p_subscription_id;
    IF NOT FOUND THEN
        IF NOT is_operator THEN RETURN '403'::jsonb; END IF;
        RETURN '404'::jsonb;
    END IF;

    IF NOT is_operator THEN
        IF sub.subscriber_kind <> 'store' THEN
            RETURN '403'::jsonb;
        END IF;
        SELECT EXISTS (
            SELECT 1
            FROM merchants.store_owners o
            JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
            JOIN identity.identity_links l ON l.person_id = m.person_id AND l.provider_subject = subject
            JOIN identity.store_access_grants g ON g.person_id = m.person_id AND g.store_id = o.store_id AND g.revoked_at IS NULL
            WHERE o.store_id = sub.subscriber_id
        ) INTO is_owner;
        IF NOT is_owner THEN
            RETURN '403'::jsonb;
        END IF;
    END IF;

    RETURN coalesce((
        SELECT jsonb_agg(finance.subscription_feature_entitlement_json(e) ORDER BY e.feature_code ASC)
        FROM finance.subscription_feature_entitlements e
        WHERE e.subscription_id = p_subscription_id
    ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.list_subscription_feature_entitlements(subject uuid, p_subscription_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.list_subscription_feature_entitlements(subject uuid, p_subscription_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.upsert_subscription_feature_entitlement(
    subject uuid,
    p_subscription_id bigint,
    p_feature_code text,
    p_kind text,
    p_available boolean,
    p_free_quota bigint DEFAULT NULL,
    p_used_count bigint DEFAULT 0,
    p_overage_rate_bps integer DEFAULT NULL,
    p_overage_unit_minor bigint DEFAULT NULL,
    p_overage_currency text DEFAULT NULL
) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    row_out finance.subscription_feature_entitlements;
    clean_code text := btrim(coalesce(p_feature_code, ''));
BEGIN
    SELECT o.person_id INTO actor
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
    WHERE l.provider_subject = subject
    FOR SHARE OF l, o;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    IF p_subscription_id IS NULL OR p_subscription_id < 1 THEN
        RETURN '400'::jsonb;
    END IF;
    IF char_length(clean_code) < 2 OR char_length(clean_code) > 64 OR clean_code !~ '^[a-z0-9][a-z0-9_-]*$' THEN
        RETURN '400'::jsonb;
    END IF;
    IF p_kind NOT IN ('metered', 'capacity', 'toggle') THEN
        RETURN '400'::jsonb;
    END IF;
    IF p_available IS NULL OR p_used_count IS NULL OR p_used_count < 0 THEN
        RETURN '400'::jsonb;
    END IF;
    IF p_free_quota IS NOT NULL AND p_free_quota < 0 THEN
        RETURN '400'::jsonb;
    END IF;
    IF p_overage_rate_bps IS NOT NULL AND (p_overage_rate_bps < 0 OR p_overage_rate_bps > 10000) THEN
        RETURN '400'::jsonb;
    END IF;
    IF p_overage_unit_minor IS NOT NULL AND p_overage_unit_minor < 0 THEN
        RETURN '400'::jsonb;
    END IF;
    IF (p_overage_unit_minor IS NULL) <> (p_overage_currency IS NULL) THEN
        RETURN '400'::jsonb;
    END IF;
    IF p_overage_currency IS NOT NULL AND p_overage_currency !~ '^(?:[A-Z]{3}|YER-SANAA|YER-ADEN)$' THEN
        RETURN '400'::jsonb;
    END IF;
    IF p_kind = 'toggle' AND (
        p_free_quota IS NOT NULL
        OR p_used_count <> 0
        OR p_overage_rate_bps IS NOT NULL
        OR p_overage_unit_minor IS NOT NULL
        OR p_overage_currency IS NOT NULL
    ) THEN
        RETURN '400'::jsonb;
    END IF;
    IF p_kind = 'capacity' AND (
        p_overage_rate_bps IS NOT NULL
        OR p_overage_unit_minor IS NOT NULL
        OR p_overage_currency IS NOT NULL
    ) THEN
        RETURN '400'::jsonb;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM finance.service_subscriptions WHERE id = p_subscription_id) THEN
        RETURN '404'::jsonb;
    END IF;

    INSERT INTO finance.subscription_feature_entitlements (
        subscription_id,
        feature_code,
        kind,
        available,
        free_quota,
        used_count,
        overage_rate_bps,
        overage_unit_minor,
        overage_currency
    ) VALUES (
        p_subscription_id,
        clean_code,
        p_kind,
        p_available,
        p_free_quota,
        p_used_count,
        p_overage_rate_bps,
        p_overage_unit_minor,
        p_overage_currency
    )
    ON CONFLICT (subscription_id, feature_code) DO UPDATE SET
        kind = EXCLUDED.kind,
        available = EXCLUDED.available,
        free_quota = EXCLUDED.free_quota,
        used_count = EXCLUDED.used_count,
        overage_rate_bps = EXCLUDED.overage_rate_bps,
        overage_unit_minor = EXCLUDED.overage_unit_minor,
        overage_currency = EXCLUDED.overage_currency,
        updated_at = clock_timestamp()
    RETURNING * INTO row_out;

    RETURN finance.subscription_feature_entitlement_json(row_out);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.upsert_subscription_feature_entitlement(
    subject uuid, p_subscription_id bigint, p_feature_code text, p_kind text, p_available boolean,
    p_free_quota bigint, p_used_count bigint, p_overage_rate_bps integer, p_overage_unit_minor bigint, p_overage_currency text
) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.upsert_subscription_feature_entitlement(
    subject uuid, p_subscription_id bigint, p_feature_code text, p_kind text, p_available boolean,
    p_free_quota bigint, p_used_count bigint, p_overage_rate_bps integer, p_overage_unit_minor bigint, p_overage_currency text
) TO scope_runtime;

-- +goose Down
DROP FUNCTION IF EXISTS finance.upsert_subscription_feature_entitlement(
    uuid, bigint, text, text, boolean, bigint, bigint, integer, bigint, text
);
DROP FUNCTION IF EXISTS finance.list_subscription_feature_entitlements(uuid, bigint);
DROP FUNCTION IF EXISTS finance.subscription_feature_entitlement_json(finance.subscription_feature_entitlements);
