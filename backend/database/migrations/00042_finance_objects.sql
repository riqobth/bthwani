-- +goose Up
CREATE SEQUENCE finance.account_ids
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    MAXVALUE 9007199254740991
    CACHE 1;

CREATE TABLE finance.accounts (
    id bigint NOT NULL,
    owner_type text NOT NULL,
    owner_id bigint NOT NULL,
    account_kind text NOT NULL,
    currency text NOT NULL,
    balance_minor bigint DEFAULT 0 NOT NULL,
    CONSTRAINT accounts_account_kind_check CHECK ((account_kind = ANY (ARRAY['available'::text, 'escrow'::text, 'clearing'::text, 'revenue'::text, 'expense'::text, 'payout_escrow'::text, 'earned'::text]))),
    CONSTRAINT accounts_check CHECK (((account_kind = ANY (ARRAY['clearing'::text, 'expense'::text])) OR (balance_minor >= 0))),
    CONSTRAINT accounts_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT accounts_id_check CHECK (((id >= 1) AND (id <= '9007199254740991'::bigint))),
    CONSTRAINT accounts_owner_id_check CHECK ((owner_id >= 0)),
    CONSTRAINT accounts_owner_type_check CHECK ((owner_type = ANY (ARRAY['platform'::text, 'customer'::text, 'merchant'::text, 'captain'::text])))
);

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

CREATE TABLE finance.captain_coverage_totals (
    captain_id bigint NOT NULL,
    currency text NOT NULL,
    balance_minor bigint NOT NULL,
    CONSTRAINT captain_coverage_totals_balance_minor_check CHECK (((balance_minor >= 0) AND (balance_minor <= '9007199254740991'::bigint))),
    CONSTRAINT captain_coverage_totals_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text))
);

CREATE TABLE finance.captain_pay_cutover (
    singleton boolean DEFAULT true NOT NULL,
    installed_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT captain_pay_cutover_singleton_check CHECK (singleton)
);

CREATE TABLE finance.cod_reservations (
    order_id bigint NOT NULL,
    assignment_revision bigint NOT NULL,
    captain_person_id bigint NOT NULL,
    account_id bigint NOT NULL,
    currency text NOT NULL,
    amount_minor bigint NOT NULL,
    state text NOT NULL,
    CONSTRAINT cod_reservations_amount_minor_check CHECK (((amount_minor >= 1) AND (amount_minor <= '9007199254740991'::bigint))),
    CONSTRAINT cod_reservations_assignment_revision_check CHECK ((assignment_revision > 0)),
    CONSTRAINT cod_reservations_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT cod_reservations_state_check CHECK ((state = ANY (ARRAY['reserved'::text, 'released'::text, 'collected'::text])))
);

CREATE TABLE finance.cod_source_allocations (
    order_id bigint NOT NULL,
    assignment_revision bigint NOT NULL,
    funded_minor bigint NOT NULL,
    earned_minor bigint NOT NULL,
    CONSTRAINT cod_source_allocations_check CHECK (((((funded_minor)::numeric + (earned_minor)::numeric) >= (1)::numeric) AND (((funded_minor)::numeric + (earned_minor)::numeric) <= ('9007199254740991'::bigint)::numeric))),
    CONSTRAINT cod_source_allocations_earned_minor_check CHECK ((earned_minor >= 0)),
    CONSTRAINT cod_source_allocations_funded_minor_check CHECK ((funded_minor >= 0))
);

CREATE VIEW finance.customer_wallets AS
 SELECT l.provider_subject,
    a.id AS account_id,
    a.currency,
    a.balance_minor
   FROM (finance.accounts a
     JOIN identity.identity_links l ON ((l.person_id = a.owner_id)))
  WHERE ((a.owner_type = 'customer'::text) AND (a.account_kind = 'available'::text));

CREATE SEQUENCE finance.entry_ids
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    MAXVALUE 9007199254740991
    CACHE 1;

CREATE VIEW finance.entry_summaries AS
 SELECT id AS entry_id,
    reference_type,
    reference_id,
    currency,
    amount_minor
   FROM finance.journal_entries;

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

CREATE VIEW finance.merchant_wallets AS
 SELECT l.provider_subject,
    m.id AS merchant_id,
    a.id AS account_id,
    a.currency,
    a.balance_minor
   FROM ((finance.accounts a
     JOIN merchants.merchants m ON (((m.id = a.owner_id) AND (m.state = 'active'::text))))
     JOIN identity.identity_links l ON ((l.person_id = m.person_id)))
  WHERE ((a.owner_type = 'merchant'::text) AND (a.account_kind = 'available'::text));

CREATE VIEW finance.operator_accounts AS
 SELECT id,
    owner_type,
    owner_id,
    account_kind,
    currency,
    balance_minor
   FROM finance.accounts;

CREATE TABLE finance.store_commissions (
    store_id bigint NOT NULL,
    commission_bps integer NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    CONSTRAINT store_commissions_commission_bps_check CHECK (((commission_bps >= 0) AND (commission_bps <= 5000))),
    CONSTRAINT store_commissions_revision_check CHECK (((revision >= 1) AND (revision <= '9007199254740991'::bigint)))
);

CREATE VIEW finance.operator_store_commissions AS
 SELECT s.id AS store_id,
    s.name AS store_name,
    COALESCE(sc.commission_bps, 500) AS commission_bps
   FROM (merchants.stores s
     LEFT JOIN finance.store_commissions sc ON ((sc.store_id = s.id)));

CREATE TABLE finance.order_commission_terms (
    order_id bigint NOT NULL,
    commission_bps integer NOT NULL,
    source text NOT NULL,
    captured_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    agreement_version_id uuid,
    CONSTRAINT order_commission_terms_commission_bps_check CHECK (((commission_bps >= 0) AND (commission_bps <= 5000))),
    CONSTRAINT order_commission_terms_source_check CHECK ((((source = ANY (ARRAY['preview_configured'::text, 'preview_default'::text])) AND (agreement_version_id IS NULL)) OR ((source = 'preview_agreement'::text) AND (agreement_version_id IS NOT NULL))))
);

CREATE VIEW finance.operator_unsettled_orders AS
 SELECT o.id AS order_id,
    o.store_id,
    o.currency,
    o.total_minor,
    t.commission_bps
   FROM (commerce.orders o
     LEFT JOIN finance.order_commission_terms t ON ((t.order_id = o.id)))
  WHERE ((o.status = 'completed'::text) AND ((EXISTS ( SELECT
           FROM finance.journal_entries e
          WHERE (e.idempotency_key = ('order_hold:'::text || (o.id)::text)))) OR (EXISTS ( SELECT
           FROM finance.cod_custody c
          WHERE ((c.order_id = o.id) AND ((c.status = 'handed_over'::text) OR (EXISTS ( SELECT
                   FROM finance.order_tenders s
                  WHERE ((s.order_id = o.id) AND (s.mode = 'cash'::text))))))))) AND (NOT (EXISTS ( SELECT
           FROM finance.journal_entries e
          WHERE (e.idempotency_key = ANY (ARRAY[('order_release:'::text || (o.id)::text), ('order_settle:'::text || (o.id)::text)]))))));

CREATE TABLE finance.order_payment_attempts (
    request_id uuid NOT NULL,
    order_id bigint NOT NULL,
    customer_person_id bigint NOT NULL,
    order_revision bigint NOT NULL,
    amount_minor bigint NOT NULL,
    currency text NOT NULL,
    hold_entry_id bigint NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT order_payment_attempts_amount_minor_check CHECK (((amount_minor >= 1) AND (amount_minor <= '9007199254740991'::bigint))),
    CONSTRAINT order_payment_attempts_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT order_payment_attempts_order_revision_check CHECK ((order_revision > 0)),
    CONSTRAINT order_payment_attempts_request_id_check CHECK ((request_id <> '00000000-0000-0000-0000-000000000000'::uuid))
);

CREATE TABLE finance.order_tender_splits (
    order_id bigint NOT NULL,
    wallet_minor bigint NOT NULL,
    cash_minor bigint NOT NULL,
    currency text NOT NULL,
    CONSTRAINT order_tender_splits_cash_minor_check CHECK (((cash_minor >= 1) AND (cash_minor <= '9007199254740991'::bigint))),
    CONSTRAINT order_tender_splits_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT order_tender_splits_wallet_minor_check CHECK (((wallet_minor >= 1) AND (wallet_minor <= '9007199254740991'::bigint)))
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

CREATE TABLE finance.postings (
    id bigint NOT NULL,
    entry_id bigint NOT NULL,
    account_id bigint NOT NULL,
    amount_minor bigint NOT NULL,
    CONSTRAINT postings_amount_minor_check CHECK ((amount_minor <> 0))
);

ALTER TABLE finance.postings ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME finance.postings_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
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

CREATE VIEW finance.synthetic_all_payouts AS
 SELECT p.request_id,
    p.owner_subject,
    'merchant'::text AS role,
    p.merchant_id,
    NULL::bigint AS captain_id,
    p.person_id,
    p.provider,
    p.wallet_ref,
    p.binding_version,
    p.currency,
    p.amount,
    p.hold_entry_id,
    p.created_at
   FROM finance.synthetic_merchant_payouts p
UNION ALL
 SELECT p.request_id,
    p.owner_subject,
    'captain'::text AS role,
    NULL::bigint AS merchant_id,
    p.person_id AS captain_id,
    p.person_id,
    p.provider,
    p.wallet_ref,
    p.binding_version,
    p.currency,
    p.amount,
    p.hold_entry_id,
    p.created_at
   FROM finance.synthetic_captain_payouts p;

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

CREATE VIEW finance.synthetic_all_payout_receipts AS
 SELECT p.request_id,
    p.owner_subject,
    p.role,
    p.merchant_id,
    p.captain_id,
    p.person_id,
    p.provider,
    p.wallet_ref,
    p.binding_version,
    p.currency,
    p.amount,
    p.hold_entry_id,
    p.created_at,
    r.decision,
    r.reason,
    r.reviewed_at,
    COALESCE(t.status, r.decision, 'pending'::text) AS status,
    COALESCE(t.settlement_entry_id, r.release_entry_id) AS settlement_entry_id
   FROM ((finance.synthetic_all_payouts p
     LEFT JOIN finance.synthetic_payout_reviews r USING (request_id))
     LEFT JOIN finance.synthetic_payout_results t ON (((t.request_id = p.request_id) AND (t.status = ANY (ARRAY['confirmed'::text, 'failed'::text])))));

CREATE TABLE finance.synthetic_captain_pay_approvers (
    person_id bigint NOT NULL,
    enabled boolean DEFAULT true NOT NULL
);

CREATE TABLE finance.synthetic_captain_pay_assignments (
    order_id bigint NOT NULL,
    assignment_revision bigint NOT NULL,
    captain_id bigint NOT NULL,
    policy_version bigint NOT NULL
);

ALTER TABLE finance.synthetic_captain_pay_policies ALTER COLUMN version ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME finance.synthetic_captain_pay_policies_version_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE finance.synthetic_captain_payout_cancellations (
    request_id uuid NOT NULL,
    owner_subject uuid NOT NULL,
    person_id bigint NOT NULL,
    canceled_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL
);

CREATE TABLE finance.synthetic_captain_wallet_bindings (
    provider text NOT NULL,
    wallet_ref uuid NOT NULL,
    person_id bigint NOT NULL
);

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

CREATE TABLE finance.synthetic_captain_wallet_versions (
    person_id bigint NOT NULL,
    provider text NOT NULL,
    version bigint NOT NULL,
    wallet_ref uuid NOT NULL,
    request_id uuid,
    CONSTRAINT synthetic_captain_wallet_versions_check CHECK (((version = 0) = (request_id IS NULL))),
    CONSTRAINT synthetic_captain_wallet_versions_version_check CHECK (((version >= 0) AND (version <= '9007199254740991'::bigint)))
);

CREATE TABLE finance.synthetic_customer_wallet_bindings (
    provider text NOT NULL,
    wallet_ref uuid NOT NULL,
    person_id bigint NOT NULL,
    CONSTRAINT synthetic_customer_wallet_bindings_provider_check CHECK ((provider = ANY (ARRAY['synthetic-a'::text, 'synthetic-b'::text]))),
    CONSTRAINT synthetic_customer_wallet_bindings_wallet_ref_check CHECK ((wallet_ref <> '00000000-0000-0000-0000-000000000000'::uuid))
);

CREATE TABLE finance.synthetic_customer_wallet_versions (
    person_id bigint NOT NULL,
    provider text NOT NULL,
    version bigint NOT NULL,
    wallet_ref uuid NOT NULL,
    request_id uuid NOT NULL,
    CONSTRAINT synthetic_customer_wallet_versions_version_check CHECK (((version >= 1) AND (version <= '9007199254740991'::bigint)))
);

CREATE TABLE finance.synthetic_merchant_payout_cancellations (
    request_id uuid NOT NULL,
    owner_subject uuid NOT NULL,
    merchant_id bigint NOT NULL,
    person_id bigint NOT NULL,
    canceled_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT synthetic_merchant_payout_cancellations_request_id_check CHECK ((request_id <> '00000000-0000-0000-0000-000000000000'::uuid))
);

CREATE VIEW finance.synthetic_merchant_payout_results AS
 SELECT r.request_id,
    r.status,
    r.reviewer_person_id,
    r.settlement_entry_id,
    r.observed_at
   FROM (finance.synthetic_payout_results r
     JOIN finance.synthetic_merchant_payouts p USING (request_id));

CREATE VIEW finance.synthetic_merchant_payout_reviews AS
 SELECT r.request_id,
    r.reviewer_person_id,
    r.decision,
    r.reason,
    r.release_entry_id,
    r.reviewed_at
   FROM (finance.synthetic_payout_reviews r
     JOIN finance.synthetic_merchant_payouts p USING (request_id));

CREATE TABLE finance.synthetic_merchant_wallet_bindings (
    provider text NOT NULL,
    wallet_ref uuid NOT NULL,
    person_id bigint NOT NULL,
    merchant_id bigint NOT NULL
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

CREATE TABLE finance.synthetic_merchant_wallet_versions (
    merchant_id bigint NOT NULL,
    person_id bigint NOT NULL,
    provider text NOT NULL,
    version bigint NOT NULL,
    wallet_ref uuid NOT NULL,
    request_id uuid,
    CONSTRAINT synthetic_merchant_wallet_versions_check CHECK (((version = 0) = (request_id IS NULL))),
    CONSTRAINT synthetic_merchant_wallet_versions_version_check CHECK (((version >= 0) AND (version <= '9007199254740991'::bigint)))
);

CREATE TABLE finance.synthetic_payout_identities (
    request_id uuid NOT NULL,
    role text NOT NULL,
    CONSTRAINT synthetic_payout_identities_request_id_check CHECK ((request_id <> '00000000-0000-0000-0000-000000000000'::uuid)),
    CONSTRAINT synthetic_payout_identities_role_check CHECK ((role = ANY (ARRAY['merchant'::text, 'captain'::text])))
);

CREATE VIEW finance.synthetic_payout_receipt_data AS
 SELECT p.request_id,
    p.owner_subject,
    p.merchant_id,
    p.person_id,
    p.provider,
    p.wallet_ref,
    p.binding_version,
    p.currency,
    p.amount,
    p.hold_entry_id,
    p.created_at,
    r.decision,
    r.reason,
    r.reviewed_at,
    COALESCE(t.status, r.decision, 'pending'::text) AS status,
    COALESCE(t.settlement_entry_id, r.release_entry_id) AS settlement_entry_id
   FROM ((finance.synthetic_merchant_payouts p
     LEFT JOIN finance.synthetic_payout_reviews r USING (request_id))
     LEFT JOIN finance.synthetic_payout_results t ON (((t.request_id = p.request_id) AND (t.status = ANY (ARRAY['confirmed'::text, 'failed'::text])))));

CREATE TABLE finance.synthetic_payout_reviewers (
    person_id bigint NOT NULL,
    enabled boolean DEFAULT true NOT NULL
);

CREATE TABLE finance.synthetic_refund_approvers (
    person_id bigint NOT NULL,
    enabled boolean DEFAULT true NOT NULL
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

CREATE TABLE finance.synthetic_wallet_owners (
    provider text NOT NULL,
    wallet_ref uuid NOT NULL,
    person_id bigint NOT NULL,
    role text NOT NULL,
    CONSTRAINT synthetic_wallet_owners_provider_check CHECK ((provider = ANY (ARRAY['synthetic-a'::text, 'synthetic-b'::text]))),
    CONSTRAINT synthetic_wallet_owners_role_check CHECK ((role = ANY (ARRAY['customer'::text, 'merchant'::text, 'captain'::text]))),
    CONSTRAINT synthetic_wallet_owners_wallet_ref_check CHECK ((wallet_ref <> '00000000-0000-0000-0000-000000000000'::uuid))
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
