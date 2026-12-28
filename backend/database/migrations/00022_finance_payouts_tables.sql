-- +goose Up

CREATE TABLE finance.synthetic_payouts (
    request_id uuid NOT NULL,
    role text NOT NULL,
    owner_subject uuid NOT NULL,
    person_id bigint NOT NULL,
    merchant_id bigint,
    provider text NOT NULL,
    wallet_ref uuid NOT NULL,
    binding_version bigint NOT NULL,
    currency text NOT NULL,
    amount bigint NOT NULL,
    hold_entry_id bigint NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT synthetic_payouts_amount_check CHECK (((amount >= 1) AND (amount <= '9007199254740991'::bigint))),
    CONSTRAINT synthetic_payouts_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT synthetic_payouts_provider_check CHECK ((provider = ANY (ARRAY['synthetic-a'::text, 'synthetic-b'::text]))),
    CONSTRAINT synthetic_payouts_request_id_check CHECK ((request_id <> '00000000-0000-0000-0000-000000000000'::uuid)),
    CONSTRAINT synthetic_payouts_role_check CHECK ((role = ANY (ARRAY['merchant'::text, 'captain'::text]))),
    CONSTRAINT synthetic_payouts_role_merchant_check CHECK (((role = 'merchant'::text) = (merchant_id IS NOT NULL)))
);

CREATE TABLE finance.synthetic_payout_cancellations (
    request_id uuid NOT NULL,
    role text NOT NULL,
    owner_subject uuid NOT NULL,
    person_id bigint NOT NULL,
    merchant_id bigint,
    canceled_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT synthetic_payout_cancellations_request_id_check CHECK ((request_id <> '00000000-0000-0000-0000-000000000000'::uuid)),
    CONSTRAINT synthetic_payout_cancellations_role_check CHECK ((role = ANY (ARRAY['merchant'::text, 'captain'::text]))),
    CONSTRAINT synthetic_payout_cancellations_role_merchant_check CHECK (((role = 'merchant'::text) = (merchant_id IS NOT NULL)))
);

CREATE TABLE finance.synthetic_payout_results (
    request_id uuid NOT NULL,
    status text NOT NULL,
    reviewer_person_id bigint NOT NULL,
    settlement_entry_id bigint,
    observed_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT synthetic_payout_results_check CHECK (((status <> 'pending'::text) = (settlement_entry_id IS NOT NULL))),
    CONSTRAINT synthetic_payout_results_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'confirmed'::text, 'failed'::text])))
);

CREATE TABLE finance.synthetic_payout_reviews (
    request_id uuid NOT NULL,
    reviewer_person_id bigint NOT NULL,
    decision text NOT NULL,
    reason text NOT NULL,
    release_entry_id bigint,
    reviewed_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT synthetic_payout_reviews_check CHECK (((decision = 'rejected'::text) = (release_entry_id IS NOT NULL))),
    CONSTRAINT synthetic_payout_reviews_decision_check CHECK ((decision = ANY (ARRAY['approved'::text, 'rejected'::text]))),
    CONSTRAINT synthetic_payout_reviews_reason_check CHECK (((char_length(reason) >= 1) AND (char_length(reason) <= 500) AND (reason = btrim(reason))))
);

CREATE TABLE finance.synthetic_payout_reviewers (
    person_id bigint NOT NULL,
    enabled boolean DEFAULT true NOT NULL
);
