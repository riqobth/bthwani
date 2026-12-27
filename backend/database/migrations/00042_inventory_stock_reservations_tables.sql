-- +goose Up

CREATE TABLE inventory.expired_hold_replacements (
    order_id bigint NOT NULL,
    expected_revision bigint NOT NULL,
    actor_id bigint NOT NULL,
    allocations jsonb NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT expired_hold_replacements_allocations_check CHECK ((jsonb_typeof(allocations) = 'array'::text))
);

CREATE TABLE inventory.reservation_lot_allocations (
    order_id bigint NOT NULL,
    stock_id uuid NOT NULL,
    lots jsonb NOT NULL,
    CONSTRAINT reservation_lot_allocations_lots_check CHECK ((jsonb_typeof(lots) = 'array'::text))
);

CREATE TABLE inventory.reservations (
    order_id bigint NOT NULL,
    stock_id uuid NOT NULL,
    unit text NOT NULL,
    quantity integer NOT NULL,
    state text NOT NULL,
    origin text NOT NULL,
    recorded_at timestamp with time zone DEFAULT now() NOT NULL,
    resolved_at timestamp with time zone,
    CONSTRAINT reservations_check CHECK (((state <> 'held'::text) OR (resolved_at IS NULL))),
    CONSTRAINT reservations_check1 CHECK (((origin <> 'native'::text) OR (state = 'held'::text) OR (resolved_at IS NOT NULL))),
    CONSTRAINT reservations_origin_check CHECK ((origin = ANY (ARRAY['legacy_snapshot'::text, 'native'::text]))),
    CONSTRAINT reservations_quantity_check CHECK ((quantity > 0)),
    CONSTRAINT reservations_state_check CHECK ((state = ANY (ARRAY['held'::text, 'released'::text, 'consumed'::text]))),
    CONSTRAINT reservations_unit_check CHECK (((char_length(unit) >= 1) AND (char_length(unit) <= 40)))
);
