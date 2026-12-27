-- +goose Up
CREATE TABLE inventory.stock (
    available_qty integer NOT NULL,
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    sku_id uuid NOT NULL,
    unit text NOT NULL,
    parent_stock_id uuid,
    branch_store_id bigint,
    branch_id uuid,
    catalog_stock_id uuid GENERATED ALWAYS AS (COALESCE(parent_stock_id, id)) STORED,
    CONSTRAINT stock_available_qty_check CHECK ((available_qty >= 0)),
    CONSTRAINT stock_branch_basis CHECK ((((parent_stock_id IS NULL) AND (branch_store_id IS NULL) AND (branch_id IS NULL)) OR ((parent_stock_id IS NOT NULL) AND (branch_store_id IS NOT NULL) AND (branch_id IS NOT NULL) AND (parent_stock_id <> id)))),
    CONSTRAINT stock_unit_valid CHECK (((char_length(unit) >= 1) AND (char_length(unit) <= 40)))
);
