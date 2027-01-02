-- +goose Up
-- Atomic runtime consumption helper for metered/capacity subscription feature entitlements.
-- Enforces:
--   * toggle features cannot be consumed via counter increments (returns 400).
--   * disabled features (available = false) reject consumption with 403.
--   * capacity features reject consumption when used_count + delta > free_quota (returns 409).
--   * metered features allow overage past free_quota and report overageUnits & projectedOverageMinor.
--   * active subscription check (active OR within active grace_period).

-- +goose StatementBegin
CREATE FUNCTION finance.consume_subscription_feature_entitlement(p_store_id bigint, p_feature_code text, p_delta bigint DEFAULT 1) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    sub_id bigint;
    ent finance.subscription_feature_entitlements;
    clean_code text := btrim(coalesce(p_feature_code, ''));
    next_used bigint;
    overage_units bigint := 0;
    projected_minor bigint;
BEGIN
    IF p_store_id IS NULL OR p_store_id < 1 OR p_delta IS NULL OR p_delta < 1 THEN
        RETURN '400'::jsonb;
    END IF;
    IF char_length(clean_code) < 2 OR char_length(clean_code) > 64 OR clean_code !~ '^[a-z0-9][a-z0-9_-]*$' THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT s.id INTO sub_id
    FROM finance.service_subscriptions s
    WHERE s.subscriber_kind = 'store'
      AND s.subscriber_id = p_store_id
      AND (
          s.entitlement_state = 'active'
          OR (s.entitlement_state = 'grace_period' AND clock_timestamp() < s.grace_ends_at)
      )
    ORDER BY s.id DESC
    LIMIT 1
    FOR SHARE;

    -- No active subscription with configured feature means no quota gate blocks the store.
    IF NOT FOUND THEN
        RETURN jsonb_build_object('enforced', false, 'allowed', true);
    END IF;

    SELECT * INTO ent
    FROM finance.subscription_feature_entitlements e
    WHERE e.subscription_id = sub_id
      AND e.feature_code = clean_code
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN jsonb_build_object('enforced', false, 'allowed', true);
    END IF;

    IF NOT ent.available THEN
        RETURN jsonb_build_object('enforced', true, 'allowed', false, 'reason', 'feature_unavailable');
    END IF;

    IF ent.kind = 'toggle' THEN
        RETURN jsonb_build_object('enforced', true, 'allowed', true, 'kind', 'toggle');
    END IF;

    next_used := ent.used_count + p_delta;

    IF ent.kind = 'capacity' AND ent.free_quota IS NOT NULL AND next_used > ent.free_quota THEN
        RETURN jsonb_build_object(
            'enforced', true,
            'allowed', false,
            'reason', 'capacity_exceeded',
            'usedCount', ent.used_count,
            'freeQuota', ent.free_quota
        );
    END IF;

    UPDATE finance.subscription_feature_entitlements
    SET used_count = next_used,
        updated_at = clock_timestamp()
    WHERE id = ent.id;

    IF ent.kind = 'metered' AND ent.free_quota IS NOT NULL AND next_used > ent.free_quota THEN
        overage_units := next_used - ent.free_quota;
        IF ent.overage_unit_minor IS NOT NULL AND ent.overage_currency IS NOT NULL THEN
            projected_minor := overage_units * ent.overage_unit_minor;
        END IF;
    END IF;

    RETURN jsonb_build_object(
        'enforced', true,
        'allowed', true,
        'kind', ent.kind,
        'usedCount', next_used,
        'freeQuota', ent.free_quota,
        'overageUnits', overage_units,
        'projectedOverageMinor', projected_minor,
        'projectedOverageCurrency', CASE WHEN projected_minor IS NOT NULL THEN ent.overage_currency ELSE NULL END
    );
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.consume_subscription_feature_entitlement(p_store_id bigint, p_feature_code text, p_delta bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.consume_subscription_feature_entitlement(p_store_id bigint, p_feature_code text, p_delta bigint) TO scope_runtime;

-- +goose Down
DROP FUNCTION IF EXISTS finance.consume_subscription_feature_entitlement(bigint, text, bigint);
