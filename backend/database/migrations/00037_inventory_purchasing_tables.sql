-- +goose Up

CREATE TABLE inventory.purchase_batches (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    request_id uuid NOT NULL,
    actor_id bigint NOT NULL,
    store_id bigint NOT NULL,
    supplier_id uuid NOT NULL,
    supplier_name text NOT NULL,
    lines_input jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL
);

CREATE TABLE inventory.purchase_receipt_lots (
    receipt_id uuid NOT NULL,
    store_id bigint NOT NULL,
    stock_id uuid NOT NULL,
    lot_code text NOT NULL,
    expires_on date,
    CONSTRAINT purchase_receipt_lots_expires_on_check CHECK (((expires_on IS NULL) OR ((expires_on >= '1900-01-01'::date) AND (expires_on <= '2090-12-31'::date)))),
    CONSTRAINT purchase_receipt_lots_lot_code_check CHECK (((char_length(lot_code) >= 1) AND (char_length(lot_code) <= 80) AND (lot_code = btrim(lot_code)) AND (lot_code !~ '[[:cntrl:]]'::text)))
);

CREATE TABLE inventory.purchase_delivery_rejections (
    request_id uuid NOT NULL,
    order_id uuid NOT NULL,
    stock_id uuid NOT NULL,
    actor_id bigint NOT NULL,
    quantity integer NOT NULL,
    reference text NOT NULL,
    reason text NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT purchase_delivery_rejections_quantity_check CHECK ((quantity > 0)),
    CONSTRAINT purchase_delivery_rejections_reason_check CHECK (((char_length(reason) >= 1) AND (char_length(reason) <= 240) AND (reason = btrim(reason)) AND (reason !~ '[[:cntrl:]]'::text))),
    CONSTRAINT purchase_delivery_rejections_reference_check CHECK (((char_length(reference) >= 1) AND (char_length(reference) <= 120) AND (reference = btrim(reference)) AND (reference !~ '[[:cntrl:]]'::text)))
);

CREATE TABLE inventory.suppliers (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    request_id uuid NOT NULL,
    actor_id bigint NOT NULL,
    store_id bigint NOT NULL,
    name text NOT NULL,
    active boolean DEFAULT true NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT suppliers_name_check CHECK (((char_length(name) >= 1) AND (char_length(name) <= 120) AND (name = btrim(name)) AND (name !~ '[[:cntrl:]]'::text))),
    CONSTRAINT suppliers_revision_check CHECK ((revision > 0))
);

CREATE TABLE inventory.purchase_batch_lines (
    batch_id uuid NOT NULL,
    order_id uuid NOT NULL
);

CREATE TABLE inventory.purchase_order_cancellations (
    request_id uuid NOT NULL,
    order_id uuid NOT NULL,
    quantity integer NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    actor_id bigint,
    CONSTRAINT purchase_order_cancellations_quantity_check CHECK ((quantity > 0))
);

CREATE TABLE inventory.purchase_order_receipts (
    receipt_id uuid NOT NULL,
    order_id uuid NOT NULL
);

CREATE TABLE inventory.purchase_orders (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    request_id uuid NOT NULL,
    actor_id bigint NOT NULL,
    store_id bigint NOT NULL,
    offer_id bigint NOT NULL,
    stock_id uuid NOT NULL,
    supplier text NOT NULL,
    unit text NOT NULL,
    quantity integer NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    supplier_id uuid,
    stock_unit_epoch bigint DEFAULT 0 NOT NULL,
    measured_kind text,
    CONSTRAINT purchase_orders_measured_kind_check CHECK ((measured_kind = ANY (ARRAY['mass'::text, 'volume'::text, 'length'::text]))),
    CONSTRAINT purchase_orders_quantity_check CHECK ((quantity > 0)),
    CONSTRAINT purchase_orders_stock_unit_epoch_check CHECK ((stock_unit_epoch >= '-1'::integer)),
    CONSTRAINT purchase_orders_supplier_check CHECK (((char_length(supplier) >= 1) AND (char_length(supplier) <= 120) AND (supplier = btrim(supplier)) AND (supplier !~ '[[:cntrl:]]'::text)))
);
