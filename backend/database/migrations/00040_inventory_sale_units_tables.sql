-- +goose Up

CREATE TABLE inventory.variable_sale_units (
    stock_id uuid NOT NULL,
    kind text NOT NULL,
    basis_base integer DEFAULT 1000 NOT NULL,
    CONSTRAINT variable_sale_units_basis_base_check CHECK ((basis_base = 1000)),
    CONSTRAINT variable_sale_units_kind_check CHECK ((kind = ANY (ARRAY['mass'::text, 'volume'::text, 'length'::text])))
);

CREATE TABLE inventory.fixed_sale_packs (
    stock_id uuid NOT NULL,
    kind text NOT NULL,
    base_amount bigint NOT NULL,
    CONSTRAINT fixed_sale_packs_base_amount_check CHECK (((base_amount >= 1) AND (base_amount <= '9007199254740991'::bigint))),
    CONSTRAINT fixed_sale_packs_kind_check CHECK ((kind = ANY (ARRAY['mass'::text, 'volume'::text, 'length'::text])))
);
