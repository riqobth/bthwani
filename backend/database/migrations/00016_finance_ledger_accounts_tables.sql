-- +goose Up

CREATE SEQUENCE finance.entry_ids
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    MAXVALUE 9007199254740991
    CACHE 1;

CREATE SEQUENCE finance.account_ids
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    MAXVALUE 9007199254740991
    CACHE 1;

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
