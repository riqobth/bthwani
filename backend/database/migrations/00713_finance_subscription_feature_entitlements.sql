-- +goose Up
-- Three-kind feature entitlement model layered on top of finance.service_subscriptions:
--   * metered:  free_quota + used_count + optional overage pricing (per-unit minor or bps)
--   * capacity: optional concurrent free_quota + used_count (no overage charge)
--   * toggle:   boolean available flag only (no quota, no usage counter, no overage)

CREATE TABLE finance.subscription_feature_entitlements (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    subscription_id bigint NOT NULL REFERENCES finance.service_subscriptions(id) ON DELETE CASCADE,
    feature_code text NOT NULL CHECK (
        char_length(feature_code) BETWEEN 2 AND 64
        AND feature_code = btrim(feature_code)
        AND feature_code ~ '^[a-z0-9][a-z0-9_-]*$'
    ),
    kind text NOT NULL CHECK (kind IN ('metered', 'capacity', 'toggle')),
    available boolean NOT NULL DEFAULT true,
    free_quota bigint CHECK (free_quota IS NULL OR free_quota >= 0),
    used_count bigint NOT NULL DEFAULT 0 CHECK (used_count >= 0),
    overage_rate_bps integer CHECK (overage_rate_bps IS NULL OR overage_rate_bps BETWEEN 0 AND 10000),
    overage_unit_minor bigint CHECK (overage_unit_minor IS NULL OR overage_unit_minor >= 0),
    overage_currency text CHECK (
        overage_currency IS NULL OR overage_currency ~ '^(?:[A-Z]{3}|YER-SANAA|YER-ADEN)$'
    ),
    created_at timestamp with time zone NOT NULL DEFAULT clock_timestamp(),
    updated_at timestamp with time zone NOT NULL DEFAULT clock_timestamp(),
    CONSTRAINT subscription_feature_entitlements_unique_code UNIQUE (subscription_id, feature_code),
    CONSTRAINT subscription_feature_entitlements_toggle_shape CHECK (
        kind <> 'toggle' OR (
            free_quota IS NULL
            AND used_count = 0
            AND overage_rate_bps IS NULL
            AND overage_unit_minor IS NULL
            AND overage_currency IS NULL
        )
    ),
    CONSTRAINT subscription_feature_entitlements_overage_currency_pair CHECK (
        (overage_unit_minor IS NULL) = (overage_currency IS NULL)
    ),
    CONSTRAINT subscription_feature_entitlements_capacity_no_overage CHECK (
        kind <> 'capacity' OR (
            overage_rate_bps IS NULL
            AND overage_unit_minor IS NULL
            AND overage_currency IS NULL
        )
    )
);

CREATE INDEX subscription_feature_entitlements_sub_idx
    ON finance.subscription_feature_entitlements (subscription_id, feature_code);

-- +goose Down
DROP TABLE IF EXISTS finance.subscription_feature_entitlements;
