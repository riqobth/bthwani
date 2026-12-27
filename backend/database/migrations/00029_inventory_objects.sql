-- +goose Up
CREATE TABLE inventory.variable_sale_units (
    stock_id uuid NOT NULL,
    kind text NOT NULL,
    basis_base integer DEFAULT 1000 NOT NULL,
    CONSTRAINT variable_sale_units_basis_base_check CHECK ((basis_base = 1000)),
    CONSTRAINT variable_sale_units_kind_check CHECK ((kind = ANY (ARRAY['mass'::text, 'volume'::text, 'length'::text])))
);
