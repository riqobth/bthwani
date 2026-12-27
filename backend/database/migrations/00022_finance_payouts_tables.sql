-- +goose Up

CREATE TABLE finance.synthetic_captain_payouts (
    request_id uuid NOT NULL,
    owner_subject uuid NOT NULL,
    person_id bigint NOT NULL,
    provider text NOT NULL,
    wallet_ref uuid NOT NULL,
    binding_version bigint NOT NULL,
    currency text NOT NULL,
    amount bigint NOT NULL,
    hold_entry_id bigint NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT synthetic_captain_payouts_amount_check CHECK (((amount >= 1) AND (amount <= '9007199254740991'::bigint))),
    CONSTRAINT synthetic_captain_payouts_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT synthetic_captain_payouts_provider_check CHECK ((provider = ANY (ARRAY['synthetic-a'::text, 'synthetic-b'::text])))
);

CREATE TABLE finance.synthetic_merchant_payouts (
    request_id uuid NOT NULL,
    owner_subject uuid NOT NULL,
    merchant_id bigint NOT NULL,
    person_id bigint NOT NULL,
    provider text NOT NULL,
    wallet_ref uuid NOT NULL,
    binding_version bigint NOT NULL,
    currency text NOT NULL,
    amount bigint NOT NULL,
    hold_entry_id bigint NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT synthetic_merchant_payouts_amount_check CHECK (((amount >= 1) AND (amount <= '9007199254740991'::bigint))),
    CONSTRAINT synthetic_merchant_payouts_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT synthetic_merchant_payouts_provider_check CHECK ((provider = ANY (ARRAY['synthetic-a'::text, 'synthetic-b'::text]))),
    CONSTRAINT synthetic_merchant_payouts_request_id_check CHECK ((request_id <> '00000000-0000-0000-0000-000000000000'::uuid))
);

CREATE TABLE finance.synthetic_payout_results (
    request_id uuid CONSTRAINT synthetic_merchant_payout_results_request_id_not_null NOT NULL,
    status text CONSTRAINT synthetic_merchant_payout_results_status_not_null NOT NULL,
    reviewer_person_id bigint CONSTRAINT synthetic_merchant_payout_results_reviewer_person_id_not_null NOT NULL,
    settlement_entry_id bigint,
    observed_at timestamp with time zone DEFAULT clock_timestamp() CONSTRAINT synthetic_merchant_payout_results_observed_at_not_null NOT NULL,
    CONSTRAINT synthetic_merchant_payout_results_check CHECK (((status <> 'pending'::text) = (settlement_entry_id IS NOT NULL))),
    CONSTRAINT synthetic_merchant_payout_results_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'confirmed'::text, 'failed'::text])))
);

CREATE TABLE finance.synthetic_payout_reviews (
    request_id uuid CONSTRAINT synthetic_merchant_payout_reviews_request_id_not_null NOT NULL,
    reviewer_person_id bigint CONSTRAINT synthetic_merchant_payout_reviews_reviewer_person_id_not_null NOT NULL,
    decision text CONSTRAINT synthetic_merchant_payout_reviews_decision_not_null NOT NULL,
    reason text CONSTRAINT synthetic_merchant_payout_reviews_reason_not_null NOT NULL,
    release_entry_id bigint,
    reviewed_at timestamp with time zone DEFAULT clock_timestamp() CONSTRAINT synthetic_merchant_payout_reviews_reviewed_at_not_null NOT NULL,
    CONSTRAINT synthetic_merchant_payout_reviews_check CHECK (((decision = 'rejected'::text) = (release_entry_id IS NOT NULL))),
    CONSTRAINT synthetic_merchant_payout_reviews_decision_check CHECK ((decision = ANY (ARRAY['approved'::text, 'rejected'::text]))),
    CONSTRAINT synthetic_merchant_payout_reviews_reason_check CHECK (((char_length(reason) >= 1) AND (char_length(reason) <= 500) AND (reason = btrim(reason))))
);

CREATE TABLE finance.synthetic_captain_payout_cancellations (
    request_id uuid NOT NULL,
    owner_subject uuid NOT NULL,
    person_id bigint NOT NULL,
    canceled_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL
);

CREATE TABLE finance.synthetic_merchant_payout_cancellations (
    request_id uuid NOT NULL,
    owner_subject uuid NOT NULL,
    merchant_id bigint NOT NULL,
    person_id bigint NOT NULL,
    canceled_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT synthetic_merchant_payout_cancellations_request_id_check CHECK ((request_id <> '00000000-0000-0000-0000-000000000000'::uuid))
);

CREATE TABLE finance.synthetic_payout_identities (
    request_id uuid NOT NULL,
    role text NOT NULL,
    CONSTRAINT synthetic_payout_identities_request_id_check CHECK ((request_id <> '00000000-0000-0000-0000-000000000000'::uuid)),
    CONSTRAINT synthetic_payout_identities_role_check CHECK ((role = ANY (ARRAY['merchant'::text, 'captain'::text])))
);

CREATE TABLE finance.synthetic_payout_reviewers (
    person_id bigint NOT NULL,
    enabled boolean DEFAULT true NOT NULL
);
