-- +goose Up

CREATE TABLE inventory.branch_counts (
    request_id uuid NOT NULL,
    actor_id bigint NOT NULL,
    store_id bigint NOT NULL,
    offer_id bigint NOT NULL,
    stock_id uuid NOT NULL,
    branch_id uuid NOT NULL,
    expected_movement bigint NOT NULL,
    physical_qty integer NOT NULL,
    receipt jsonb NOT NULL,
    recorded_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT branch_counts_physical_qty_check CHECK ((physical_qty >= 0))
);

CREATE TABLE inventory.central_counts (
    request_id uuid NOT NULL,
    actor_id bigint NOT NULL,
    store_id bigint NOT NULL,
    offer_id bigint NOT NULL,
    stock_id uuid NOT NULL,
    expected_movement bigint NOT NULL,
    physical_qty integer NOT NULL,
    receipt jsonb NOT NULL,
    recorded_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT central_counts_physical_qty_check CHECK ((physical_qty >= 0))
);

CREATE TABLE inventory.count_approvals (
    request_id uuid NOT NULL,
    actor_id bigint NOT NULL,
    command jsonb NOT NULL,
    receipt jsonb NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL
);

CREATE TABLE inventory.lot_counts (
    request_id uuid NOT NULL,
    actor_id bigint NOT NULL,
    store_id bigint NOT NULL,
    offer_id bigint NOT NULL,
    stock_id uuid NOT NULL,
    lot_id uuid,
    expected_movement bigint NOT NULL,
    physical_qty integer NOT NULL,
    receipt jsonb NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT lot_counts_physical_qty_check CHECK ((physical_qty >= 0))
);
