-- +goose Up

CREATE TABLE catalog.variable_offer_terms (
    item_id bigint NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    CONSTRAINT variable_offer_terms_revision_check CHECK ((revision > 0))
);

CREATE TABLE catalog.variable_offer_update_receipts (
    request_id uuid NOT NULL,
    actor_id bigint NOT NULL,
    store_id bigint NOT NULL,
    item_id bigint NOT NULL,
    expected_revision bigint NOT NULL,
    kind text NOT NULL,
    rate_minor bigint NOT NULL,
    currency text NOT NULL,
    available boolean NOT NULL,
    result_revision bigint NOT NULL,
    CONSTRAINT variable_offer_update_receipts_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT variable_offer_update_receipts_expected_revision_check CHECK ((expected_revision > 0)),
    CONSTRAINT variable_offer_update_receipts_kind_check CHECK ((kind = ANY (ARRAY['mass'::text, 'volume'::text, 'length'::text]))),
    CONSTRAINT variable_offer_update_receipts_rate_minor_check CHECK (((rate_minor >= 0) AND (rate_minor <= '9007199254740991'::bigint))),
    CONSTRAINT variable_offer_update_receipts_result_revision_check CHECK ((result_revision > 0))
);
