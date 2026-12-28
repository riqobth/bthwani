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

CREATE TABLE inventory.measured_receipt_lots (
    receipt_id uuid NOT NULL,
    store_id bigint NOT NULL,
    stock_id uuid NOT NULL,
    lot_code text NOT NULL,
    expires_on date,
    CONSTRAINT measured_receipt_lots_expires_on_check CHECK (((expires_on IS NULL) OR ((expires_on >= '1900-01-01'::date) AND (expires_on <= '2090-12-31'::date)))),
    CONSTRAINT measured_receipt_lots_lot_code_check CHECK (((char_length(lot_code) >= 1) AND (char_length(lot_code) <= 80) AND (lot_code = btrim(lot_code)) AND (lot_code !~ '[[:cntrl:]]'::text)))
);

CREATE TABLE inventory.stock_lot_adjustments (
    request_id uuid NOT NULL,
    actor_id bigint NOT NULL,
    stock_id uuid NOT NULL,
    lot_id uuid NOT NULL,
    expected_quantity integer NOT NULL,
    quantity integer NOT NULL,
    reason text NOT NULL,
    result jsonb NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT stock_lot_adjustments_quantity_check CHECK ((quantity > 0)),
    CONSTRAINT stock_lot_adjustments_reason_check CHECK ((reason = ANY (ARRAY['expired'::text, 'damaged'::text, 'count_difference'::text])))
);
