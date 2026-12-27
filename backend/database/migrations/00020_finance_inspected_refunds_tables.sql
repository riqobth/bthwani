-- +goose Up

CREATE TABLE finance.inspected_wallet_refunds (
    order_id bigint NOT NULL,
    item_id bigint NOT NULL,
    request_id uuid NOT NULL,
    evidence_version text NOT NULL,
    reason text NOT NULL,
    approved_by bigint NOT NULL,
    hold_entry_id bigint NOT NULL,
    settlement_entry_id bigint NOT NULL,
    refund_entry_id bigint NOT NULL,
    currency text NOT NULL,
    amount_minor bigint NOT NULL,
    merchant_minor bigint NOT NULL,
    platform_minor bigint NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT inspected_wallet_refunds_amount_minor_check CHECK (((amount_minor >= 1) AND (amount_minor <= '9007199254740991'::bigint))),
    CONSTRAINT inspected_wallet_refunds_check CHECK ((((merchant_minor)::numeric + (platform_minor)::numeric) = (amount_minor)::numeric)),
    CONSTRAINT inspected_wallet_refunds_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT inspected_wallet_refunds_evidence_version_check CHECK ((evidence_version ~ '^[a-f0-9]{64}$'::text)),
    CONSTRAINT inspected_wallet_refunds_merchant_minor_check CHECK ((merchant_minor > 0)),
    CONSTRAINT inspected_wallet_refunds_platform_minor_check CHECK ((platform_minor >= 0)),
    CONSTRAINT inspected_wallet_refunds_reason_check CHECK ((reason = 'full_return_verified'::text)),
    CONSTRAINT inspected_wallet_refunds_request_id_check CHECK ((request_id <> '00000000-0000-0000-0000-000000000000'::uuid))
);

CREATE TABLE finance.partial_inspected_wallet_refunds (
    order_id bigint NOT NULL,
    item_id bigint NOT NULL,
    request_id uuid NOT NULL,
    evidence_version text NOT NULL,
    reason text NOT NULL,
    approved_by bigint NOT NULL,
    hold_entry_id bigint NOT NULL,
    settlement_entry_id bigint NOT NULL,
    refund_entry_id bigint NOT NULL,
    currency text NOT NULL,
    sold_quantity integer NOT NULL,
    returned_quantity integer NOT NULL,
    amount_minor bigint NOT NULL,
    merchant_minor bigint NOT NULL,
    platform_minor bigint NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT partial_inspected_wallet_refunds_amount_minor_check CHECK (((amount_minor >= 1) AND (amount_minor <= '9007199254740991'::bigint))),
    CONSTRAINT partial_inspected_wallet_refunds_check CHECK (((returned_quantity > 0) AND (returned_quantity <= sold_quantity))),
    CONSTRAINT partial_inspected_wallet_refunds_check1 CHECK ((((merchant_minor)::numeric + (platform_minor)::numeric) = (amount_minor)::numeric)),
    CONSTRAINT partial_inspected_wallet_refunds_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT partial_inspected_wallet_refunds_evidence_version_check CHECK ((evidence_version ~ '^[a-f0-9]{64}$'::text)),
    CONSTRAINT partial_inspected_wallet_refunds_merchant_minor_check CHECK ((merchant_minor >= 0)),
    CONSTRAINT partial_inspected_wallet_refunds_platform_minor_check CHECK ((platform_minor >= 0)),
    CONSTRAINT partial_inspected_wallet_refunds_reason_check CHECK ((reason = 'partial_return_verified'::text)),
    CONSTRAINT partial_inspected_wallet_refunds_request_id_check CHECK ((request_id <> '00000000-0000-0000-0000-000000000000'::uuid)),
    CONSTRAINT partial_inspected_wallet_refunds_sold_quantity_check CHECK ((sold_quantity >= 1))
);

CREATE TABLE finance.return_evidence_attestations (
    order_id bigint NOT NULL,
    item_id bigint NOT NULL,
    evidence_version text NOT NULL,
    snapshot jsonb NOT NULL,
    attested_by bigint NOT NULL,
    attested_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT return_evidence_attestations_evidence_version_check CHECK ((evidence_version ~ '^[a-f0-9]{64}$'::text)),
    CONSTRAINT return_evidence_attestations_snapshot_check CHECK ((jsonb_typeof(snapshot) = 'object'::text))
);

CREATE TABLE finance.synthetic_refund_approvers (
    person_id bigint NOT NULL,
    enabled boolean DEFAULT true NOT NULL
);
