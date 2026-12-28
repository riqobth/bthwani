-- +goose Up

CREATE TABLE finance.cod_custody (
    order_id bigint NOT NULL,
    captain_person_id bigint NOT NULL,
    store_id bigint NOT NULL,
    currency text NOT NULL,
    amount_minor bigint NOT NULL,
    status text NOT NULL,
    collect_request_id uuid NOT NULL,
    collect_entry_id bigint NOT NULL,
    collected_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    handover_request_id uuid,
    handover_entry_id bigint,
    handed_over_by bigint,
    handed_over_at timestamp with time zone,
    CONSTRAINT cod_custody_amount_minor_check CHECK (((amount_minor >= 1) AND (amount_minor <= '9007199254740991'::bigint))),
    CONSTRAINT cod_custody_check CHECK (((status = 'handed_over'::text) = ((handover_request_id IS NOT NULL) AND (handover_entry_id IS NOT NULL) AND (handed_over_by IS NOT NULL) AND (handed_over_at IS NOT NULL)))),
    CONSTRAINT cod_custody_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT cod_custody_status_check CHECK ((status = ANY (ARRAY['collected'::text, 'handed_over'::text])))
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
