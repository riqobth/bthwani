-- +goose Up

CREATE TABLE finance.agreement_activations (
    version_id uuid NOT NULL,
    store_id bigint NOT NULL,
    currency text NOT NULL,
    effective tstzrange NOT NULL,
    activated_by bigint NOT NULL,
    evidence_ref uuid NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL
);

CREATE TABLE finance.agreement_consents (
    version_id uuid NOT NULL,
    person_id bigint NOT NULL,
    evidence_ref uuid NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL
);

CREATE TABLE finance.agreement_reviews (
    version_id uuid NOT NULL,
    consenting_person_id bigint NOT NULL,
    reviewer_person_id bigint NOT NULL,
    evidence_ref uuid NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT agreement_reviews_check CHECK ((reviewer_person_id <> consenting_person_id))
);

CREATE TABLE finance.store_commissions (
    store_id bigint NOT NULL,
    commission_bps integer NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    CONSTRAINT store_commissions_commission_bps_check CHECK (((commission_bps >= 0) AND (commission_bps <= 5000))),
    CONSTRAINT store_commissions_revision_check CHECK (((revision >= 1) AND (revision <= '9007199254740991'::bigint)))
);

CREATE TABLE finance.order_commission_terms (
    order_id bigint NOT NULL,
    commission_bps integer NOT NULL,
    source text NOT NULL,
    captured_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    agreement_version_id uuid,
    CONSTRAINT order_commission_terms_commission_bps_check CHECK (((commission_bps >= 0) AND (commission_bps <= 5000))),
    CONSTRAINT order_commission_terms_source_check CHECK ((((source = ANY (ARRAY['preview_configured'::text, 'preview_default'::text])) AND (agreement_version_id IS NULL)) OR ((source = 'preview_agreement'::text) AND (agreement_version_id IS NOT NULL))))
);

CREATE TABLE finance.store_agreement_versions (
    id uuid NOT NULL,
    store_id bigint NOT NULL,
    currency text NOT NULL,
    commission_bps integer NOT NULL,
    commission_basis text NOT NULL,
    collector text NOT NULL,
    payment_mode text NOT NULL,
    rounding text NOT NULL,
    effective tstzrange NOT NULL,
    scope text NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT store_agreement_versions_collector_check CHECK ((collector = 'platform'::text)),
    CONSTRAINT store_agreement_versions_commission_basis_check CHECK ((commission_basis = 'order_total'::text)),
    CONSTRAINT store_agreement_versions_commission_bps_check CHECK (((commission_bps >= 0) AND (commission_bps <= 5000))),
    CONSTRAINT store_agreement_versions_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT store_agreement_versions_effective_check CHECK (((NOT isempty(effective)) AND lower_inc(effective) AND (NOT upper_inc(effective)) AND (NOT lower_inf(effective)) AND (NOT upper_inf(effective)) AND isfinite(lower(effective)) AND isfinite(upper(effective)))),
    CONSTRAINT store_agreement_versions_payment_mode_check CHECK ((payment_mode = ANY (ARRAY['wallet'::text, 'cash'::text, 'mixed'::text]))),
    CONSTRAINT store_agreement_versions_rounding_check CHECK ((rounding = 'truncate_minor'::text)),
    CONSTRAINT store_agreement_versions_scope_check CHECK ((scope = 'synthetic_preview'::text))
);

CREATE TABLE finance.store_commission_policy_receipts (
    request_id uuid NOT NULL,
    actor_id bigint NOT NULL,
    store_id bigint NOT NULL,
    store_name text NOT NULL,
    expected_revision bigint NOT NULL,
    commission_bps integer NOT NULL,
    previous_bps integer,
    result_revision bigint NOT NULL,
    changed boolean NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT store_commission_policy_receipts_check CHECK (((changed AND (result_revision = (expected_revision + 1))) OR ((NOT changed) AND (result_revision = expected_revision)))),
    CONSTRAINT store_commission_policy_receipts_commission_bps_check CHECK (((commission_bps >= 0) AND (commission_bps <= 5000))),
    CONSTRAINT store_commission_policy_receipts_expected_revision_check CHECK (((expected_revision >= 0) AND (expected_revision <= '9007199254740991'::bigint))),
    CONSTRAINT store_commission_policy_receipts_previous_bps_check CHECK (((previous_bps >= 0) AND (previous_bps <= 5000))),
    CONSTRAINT store_commission_policy_receipts_request_id_check CHECK ((request_id <> '00000000-0000-0000-0000-000000000000'::uuid)),
    CONSTRAINT store_commission_policy_receipts_result_revision_check CHECK (((result_revision >= 0) AND (result_revision <= '9007199254740991'::bigint)))
);

CREATE TABLE finance.store_commission_publishers (
    person_id bigint NOT NULL,
    store_id bigint NOT NULL,
    enabled boolean DEFAULT true NOT NULL
);
