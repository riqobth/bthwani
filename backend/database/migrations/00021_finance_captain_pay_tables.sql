-- +goose Up

CREATE TABLE finance.synthetic_captain_earnings (
    order_id bigint NOT NULL,
    assignment_revision bigint NOT NULL,
    captain_id bigint NOT NULL,
    entry_id bigint NOT NULL,
    confirmed_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL
);

CREATE TABLE finance.synthetic_captain_pay_policies (
    version bigint NOT NULL,
    request_id uuid NOT NULL,
    currency text NOT NULL,
    amount_minor bigint NOT NULL,
    funding text NOT NULL,
    approved_by bigint NOT NULL,
    approved_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT synthetic_captain_pay_policies_amount_minor_check CHECK (((amount_minor >= 1) AND (amount_minor <= '9007199254740991'::bigint))),
    CONSTRAINT synthetic_captain_pay_policies_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT synthetic_captain_pay_policies_funding_check CHECK ((funding = 'platform'::text)),
    CONSTRAINT synthetic_captain_pay_policies_request_id_check CHECK ((request_id <> '00000000-0000-0000-0000-000000000000'::uuid)),
    CONSTRAINT synthetic_captain_pay_policies_version_check CHECK (((version >= 1) AND (version <= '9007199254740991'::bigint)))
);

CREATE TABLE finance.captain_coverage_totals (
    captain_id bigint NOT NULL,
    currency text NOT NULL,
    balance_minor bigint NOT NULL,
    CONSTRAINT captain_coverage_totals_balance_minor_check CHECK (((balance_minor >= 0) AND (balance_minor <= '9007199254740991'::bigint))),
    CONSTRAINT captain_coverage_totals_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text))
);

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
