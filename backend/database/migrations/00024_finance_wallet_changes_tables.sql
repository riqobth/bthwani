-- +goose Up

CREATE TABLE finance.synthetic_captain_wallet_change_decisions (
    request_id uuid NOT NULL,
    reviewer_person_id bigint CONSTRAINT synthetic_captain_wallet_change_dec_reviewer_person_id_not_null NOT NULL,
    decision text NOT NULL,
    reason text NOT NULL,
    proof_id uuid,
    proof_subject uuid,
    proof_provider text,
    proof_wallet uuid,
    proof_expires timestamp with time zone,
    reviewed_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT synthetic_captain_wallet_change_decisions_check CHECK ((((decision = 'approved'::text) AND (proof_id IS NOT NULL) AND (proof_subject IS NOT NULL) AND (proof_provider IS NOT NULL) AND (proof_wallet IS NOT NULL) AND (proof_expires IS NOT NULL)) OR ((decision = 'rejected'::text) AND (proof_id IS NULL) AND (proof_subject IS NULL) AND (proof_provider IS NULL) AND (proof_wallet IS NULL) AND (proof_expires IS NULL)))),
    CONSTRAINT synthetic_captain_wallet_change_decisions_decision_check CHECK ((decision = ANY (ARRAY['approved'::text, 'rejected'::text]))),
    CONSTRAINT synthetic_captain_wallet_change_decisions_reason_check CHECK (((char_length(reason) >= 1) AND (char_length(reason) <= 500) AND (reason = btrim(reason))))
);

CREATE TABLE finance.synthetic_captain_wallet_change_requests (
    request_id uuid NOT NULL,
    subject uuid NOT NULL,
    person_id bigint NOT NULL,
    provider text NOT NULL,
    wallet_ref uuid NOT NULL,
    expected_version bigint CONSTRAINT synthetic_captain_wallet_change_reque_expected_version_not_null NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT synthetic_captain_wallet_change_requests_expected_version_check CHECK (((expected_version >= 0) AND (expected_version <= '9007199254740990'::bigint))),
    CONSTRAINT synthetic_captain_wallet_change_requests_provider_check CHECK ((provider = ANY (ARRAY['synthetic-a'::text, 'synthetic-b'::text]))),
    CONSTRAINT synthetic_captain_wallet_change_requests_request_id_check CHECK ((request_id <> '00000000-0000-0000-0000-000000000000'::uuid)),
    CONSTRAINT synthetic_captain_wallet_change_requests_wallet_ref_check CHECK ((wallet_ref <> '00000000-0000-0000-0000-000000000000'::uuid))
);

CREATE TABLE finance.synthetic_merchant_wallet_change_decisions (
    request_id uuid NOT NULL,
    reviewer_person_id bigint CONSTRAINT synthetic_merchant_wallet_change_de_reviewer_person_id_not_null NOT NULL,
    decision text NOT NULL,
    reason text NOT NULL,
    proof_id uuid,
    proof_subject uuid,
    proof_provider text,
    proof_wallet uuid,
    proof_expires timestamp with time zone,
    reviewed_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT synthetic_merchant_wallet_change_decisions_check CHECK ((((decision = 'approved'::text) AND (proof_id IS NOT NULL) AND (proof_subject IS NOT NULL) AND (proof_provider IS NOT NULL) AND (proof_wallet IS NOT NULL) AND (proof_expires IS NOT NULL)) OR ((decision = 'rejected'::text) AND (proof_id IS NULL) AND (proof_subject IS NULL) AND (proof_provider IS NULL) AND (proof_wallet IS NULL) AND (proof_expires IS NULL)))),
    CONSTRAINT synthetic_merchant_wallet_change_decisions_decision_check CHECK ((decision = ANY (ARRAY['approved'::text, 'rejected'::text]))),
    CONSTRAINT synthetic_merchant_wallet_change_decisions_reason_check CHECK (((char_length(reason) >= 1) AND (char_length(reason) <= 500) AND (reason = btrim(reason))))
);

CREATE TABLE finance.synthetic_merchant_wallet_change_requests (
    request_id uuid NOT NULL,
    subject uuid NOT NULL,
    person_id bigint NOT NULL,
    merchant_id bigint NOT NULL,
    provider text NOT NULL,
    wallet_ref uuid NOT NULL,
    expected_version bigint CONSTRAINT synthetic_merchant_wallet_change_requ_expected_version_not_null NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT synthetic_merchant_wallet_change_request_expected_version_check CHECK (((expected_version >= 0) AND (expected_version <= '9007199254740990'::bigint))),
    CONSTRAINT synthetic_merchant_wallet_change_requests_provider_check CHECK ((provider = ANY (ARRAY['synthetic-a'::text, 'synthetic-b'::text]))),
    CONSTRAINT synthetic_merchant_wallet_change_requests_request_id_check CHECK ((request_id <> '00000000-0000-0000-0000-000000000000'::uuid)),
    CONSTRAINT synthetic_merchant_wallet_change_requests_wallet_ref_check CHECK ((wallet_ref <> '00000000-0000-0000-0000-000000000000'::uuid))
);

CREATE TABLE finance.synthetic_topups (
    provider text NOT NULL,
    transfer_ref uuid NOT NULL,
    wallet_ref uuid NOT NULL,
    person_id bigint NOT NULL,
    currency text NOT NULL,
    gross bigint NOT NULL,
    fee bigint NOT NULL,
    net bigint NOT NULL,
    status text NOT NULL,
    entry_id bigint,
    CONSTRAINT synthetic_topups_check CHECK (((fee >= 0) AND (fee < gross))),
    CONSTRAINT synthetic_topups_check1 CHECK ((net = (gross - fee))),
    CONSTRAINT synthetic_topups_check2 CHECK (((status = 'confirmed'::text) = (entry_id IS NOT NULL))),
    CONSTRAINT synthetic_topups_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT synthetic_topups_gross_check CHECK (((gross >= 1) AND (gross <= '9007199254740991'::bigint))),
    CONSTRAINT synthetic_topups_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'confirmed'::text, 'failed'::text]))),
    CONSTRAINT synthetic_topups_transfer_ref_check CHECK ((transfer_ref <> '00000000-0000-0000-0000-000000000000'::uuid))
);

CREATE TABLE finance.synthetic_wallet_change_decisions (
    request_id uuid NOT NULL,
    reviewer_person_id bigint NOT NULL,
    decision text NOT NULL,
    reason text NOT NULL,
    proof_id uuid,
    proof_subject uuid,
    proof_provider text,
    proof_wallet uuid,
    proof_expires timestamp with time zone,
    reviewed_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT synthetic_wallet_change_decisions_check CHECK ((((decision = 'approved'::text) AND (proof_id IS NOT NULL) AND (proof_subject IS NOT NULL) AND (proof_provider IS NOT NULL) AND (proof_wallet IS NOT NULL) AND (proof_expires IS NOT NULL)) OR ((decision = 'rejected'::text) AND (reason <> ''::text) AND (proof_id IS NULL) AND (proof_subject IS NULL) AND (proof_provider IS NULL) AND (proof_wallet IS NULL) AND (proof_expires IS NULL)))),
    CONSTRAINT synthetic_wallet_change_decisions_decision_check CHECK ((decision = ANY (ARRAY['approved'::text, 'rejected'::text]))),
    CONSTRAINT synthetic_wallet_change_decisions_reason_check CHECK (((char_length(reason) >= 1) AND (char_length(reason) <= 500) AND (reason = btrim(reason))))
);

CREATE TABLE finance.synthetic_wallet_change_requests (
    request_id uuid NOT NULL,
    subject uuid NOT NULL,
    person_id bigint NOT NULL,
    provider text NOT NULL,
    wallet_ref uuid NOT NULL,
    expected_version bigint NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT synthetic_wallet_change_requests_expected_version_check CHECK (((expected_version >= 0) AND (expected_version <= '9007199254740990'::bigint))),
    CONSTRAINT synthetic_wallet_change_requests_provider_check CHECK ((provider = ANY (ARRAY['synthetic-a'::text, 'synthetic-b'::text]))),
    CONSTRAINT synthetic_wallet_change_requests_request_id_check CHECK ((request_id <> '00000000-0000-0000-0000-000000000000'::uuid)),
    CONSTRAINT synthetic_wallet_change_requests_wallet_ref_check CHECK ((wallet_ref <> '00000000-0000-0000-0000-000000000000'::uuid))
);

CREATE TABLE finance.synthetic_wallet_proof_ids (
    proof_id uuid NOT NULL,
    request_id uuid NOT NULL
);

CREATE TABLE finance.synthetic_wallet_request_ids (
    request_id uuid NOT NULL,
    role text NOT NULL,
    person_id bigint NOT NULL,
    merchant_id bigint,
    CONSTRAINT synthetic_wallet_request_ids_check CHECK (((role = 'merchant'::text) = (merchant_id IS NOT NULL))),
    CONSTRAINT synthetic_wallet_request_ids_role_check CHECK ((role = ANY (ARRAY['customer'::text, 'merchant'::text, 'captain'::text])))
);

CREATE TABLE finance.synthetic_wallet_reviewers (
    person_id bigint NOT NULL,
    enabled boolean DEFAULT true NOT NULL
);
