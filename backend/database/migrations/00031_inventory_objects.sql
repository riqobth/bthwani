-- +goose Up
CREATE TABLE inventory.stock_lot_balances (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    stock_id uuid NOT NULL,
    lot_id uuid NOT NULL,
    quantity integer NOT NULL,
    CONSTRAINT stock_lot_balances_quantity_check CHECK ((quantity >= 0))
);

CREATE TABLE inventory.stock_lots (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    root_stock_id uuid NOT NULL,
    code text NOT NULL,
    expires_on date,
    unit text NOT NULL
);
