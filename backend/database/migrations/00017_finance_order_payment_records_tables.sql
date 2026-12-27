-- +goose Up

CREATE TABLE finance.order_tenders (
    order_id bigint NOT NULL,
    mode text NOT NULL,
    CONSTRAINT order_tenders_mode_check CHECK ((mode = ANY (ARRAY['cash'::text, 'mixed'::text])))
);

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
