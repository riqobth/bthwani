-- +goose Up
CREATE TABLE finance.journal_entries (
    id bigint NOT NULL,
    idempotency_key text NOT NULL,
    reference_type text NOT NULL,
    reference_id bigint NOT NULL,
    currency text NOT NULL,
    amount_minor bigint NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    settled_commission_bps integer,
    CONSTRAINT journal_entries_amount_minor_check CHECK (((amount_minor >= 1) AND (amount_minor <= '9007199254740991'::bigint))),
    CONSTRAINT journal_entries_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT journal_entries_id_check CHECK (((id >= 1) AND (id <= '9007199254740991'::bigint))),
    CONSTRAINT journal_entries_reference_id_check CHECK ((reference_id >= 0)),
    CONSTRAINT journal_entries_reference_type_check CHECK ((reference_type = ANY (ARRAY['topup'::text, 'order_hold'::text, 'order_release'::text, 'order_settle'::text, 'cod_collect'::text, 'cod_handover'::text, 'payout_hold'::text, 'payout_release'::text, 'payout_settle'::text, 'captain_earn'::text, 'order_refund'::text])))
);

CREATE TABLE finance.order_tenders (
    order_id bigint NOT NULL,
    mode text NOT NULL,
    CONSTRAINT order_tenders_mode_check CHECK ((mode = ANY (ARRAY['cash'::text, 'mixed'::text])))
);
