-- +goose Up

CREATE TABLE inventory.stock_shipments (
    id uuid NOT NULL,
    actor_id bigint NOT NULL,
    store_id bigint NOT NULL,
    offer_id bigint NOT NULL,
    stock_id uuid NOT NULL,
    branch_id uuid NOT NULL,
    unit text NOT NULL,
    reference text NOT NULL,
    quantity integer NOT NULL,
    received integer DEFAULT 0 NOT NULL,
    returned integer DEFAULT 0 NOT NULL,
    lost integer DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT stock_shipments_check CHECK (((((received)::bigint + returned) + lost) <= quantity)),
    CONSTRAINT stock_shipments_lost_check CHECK ((lost >= 0)),
    CONSTRAINT stock_shipments_quantity_check CHECK ((quantity > 0)),
    CONSTRAINT stock_shipments_received_check CHECK ((received >= 0)),
    CONSTRAINT stock_shipments_reference_check CHECK (((char_length(reference) >= 1) AND (char_length(reference) <= 120) AND (reference = btrim(reference)) AND (reference !~ '[[:cntrl:]]'::text))),
    CONSTRAINT stock_shipments_returned_check CHECK ((returned >= 0))
);

CREATE TABLE inventory.shipment_lot_balances (
    shipment_id uuid NOT NULL,
    lot_id uuid NOT NULL,
    quantity integer NOT NULL,
    CONSTRAINT shipment_lot_balances_quantity_check CHECK ((quantity >= 0))
);

CREATE TABLE inventory.stock_shipment_events (
    request_id uuid NOT NULL,
    shipment_id uuid NOT NULL,
    actor_id bigint NOT NULL,
    intent jsonb NOT NULL,
    result jsonb NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL
);
