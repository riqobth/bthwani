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

CREATE TABLE inventory.variable_sale_units (
    stock_id uuid NOT NULL,
    kind text NOT NULL,
    basis_base integer DEFAULT 1000 NOT NULL,
    CONSTRAINT variable_sale_units_basis_base_check CHECK ((basis_base = 1000)),
    CONSTRAINT variable_sale_units_kind_check CHECK ((kind = ANY (ARRAY['mass'::text, 'volume'::text, 'length'::text])))
);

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

CREATE TABLE inventory.branch_transfers (
    request_id uuid NOT NULL,
    sequence_id bigint NOT NULL,
    actor_id bigint NOT NULL,
    store_id bigint NOT NULL,
    offer_id bigint NOT NULL,
    stock_id uuid NOT NULL,
    branch_stock_id uuid NOT NULL,
    branch_id uuid NOT NULL,
    direction text NOT NULL,
    quantity integer NOT NULL,
    expected_revision bigint NOT NULL,
    receipt jsonb NOT NULL,
    CONSTRAINT branch_transfers_direction_check CHECK ((direction = ANY (ARRAY['to_branch'::text, 'from_branch'::text]))),
    CONSTRAINT branch_transfers_expected_revision_check CHECK ((expected_revision > 0)),
    CONSTRAINT branch_transfers_quantity_check CHECK ((quantity > 0)),
    CONSTRAINT branch_transfers_receipt_check CHECK ((jsonb_typeof(receipt) = 'object'::text))
);

CREATE TABLE inventory.bundle_assemblies (
    request_id uuid NOT NULL,
    store_id bigint NOT NULL,
    recipe_id uuid NOT NULL,
    output_item_id bigint NOT NULL,
    actor_id bigint NOT NULL,
    bundles integer NOT NULL,
    result jsonb NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT bundle_assemblies_bundles_check CHECK (((bundles >= 1) AND (bundles <= 10000))),
    CONSTRAINT bundle_assemblies_request_id_check CHECK ((request_id <> '00000000-0000-0000-0000-000000000000'::uuid)),
    CONSTRAINT bundle_assemblies_result_check CHECK ((jsonb_typeof(result) = 'object'::text))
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

CREATE TABLE inventory.expired_hold_replacements (
    order_id bigint NOT NULL,
    expected_revision bigint NOT NULL,
    actor_id bigint NOT NULL,
    allocations jsonb NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT expired_hold_replacements_allocations_check CHECK ((jsonb_typeof(allocations) = 'array'::text))
);

CREATE TABLE inventory.fixed_sale_packs (
    stock_id uuid NOT NULL,
    kind text NOT NULL,
    base_amount bigint NOT NULL,
    CONSTRAINT fixed_sale_packs_base_amount_check CHECK (((base_amount >= 1) AND (base_amount <= '9007199254740991'::bigint))),
    CONSTRAINT fixed_sale_packs_kind_check CHECK ((kind = ANY (ARRAY['mass'::text, 'volume'::text, 'length'::text])))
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

CREATE TABLE inventory.measured_receipt_lots (
    receipt_id uuid NOT NULL,
    store_id bigint NOT NULL,
    stock_id uuid NOT NULL,
    lot_code text NOT NULL,
    expires_on date,
    CONSTRAINT measured_receipt_lots_expires_on_check CHECK (((expires_on IS NULL) OR ((expires_on >= '1900-01-01'::date) AND (expires_on <= '2090-12-31'::date)))),
    CONSTRAINT measured_receipt_lots_lot_code_check CHECK (((char_length(lot_code) >= 1) AND (char_length(lot_code) <= 80) AND (lot_code = btrim(lot_code)) AND (lot_code !~ '[[:cntrl:]]'::text)))
);

CREATE TABLE inventory.movements (
    id bigint NOT NULL,
    stock_id uuid NOT NULL,
    order_id bigint,
    kind text NOT NULL,
    origin text NOT NULL,
    previous_unit text,
    unit text NOT NULL,
    available_before integer,
    available_after integer NOT NULL,
    quantity integer,
    recorded_at timestamp with time zone DEFAULT now() NOT NULL,
    transfer_id uuid,
    receipt_id uuid,
    shipment_event_id uuid,
    assembly_id uuid,
    CONSTRAINT movement_assembly_balance CHECK ((((kind <> 'assembly_in'::text) OR (((available_after)::bigint - available_before) = quantity)) AND ((kind <> 'assembly_out'::text) OR (((available_before)::bigint - available_after) = quantity)))),
    CONSTRAINT movement_assembly_identity CHECK (((kind = ANY (ARRAY['assembly_in'::text, 'assembly_out'::text])) = (assembly_id IS NOT NULL))),
    CONSTRAINT movement_quantity_basis CHECK ((((order_id IS NOT NULL) OR (transfer_id IS NOT NULL) OR (receipt_id IS NOT NULL) OR (shipment_event_id IS NOT NULL) OR (assembly_id IS NOT NULL)) = (quantity IS NOT NULL))),
    CONSTRAINT movement_receipt_balance CHECK (((kind <> 'receive'::text) OR (((available_after)::bigint - available_before) = quantity))),
    CONSTRAINT movement_receipt_identity CHECK (((kind = 'receive'::text) = (receipt_id IS NOT NULL))),
    CONSTRAINT movement_shipment_identity CHECK (((shipment_event_id IS NULL) OR ((transfer_id IS NULL) AND (kind = ANY (ARRAY['transfer_in'::text, 'transfer_out'::text]))))),
    CONSTRAINT movement_transfer_balance CHECK ((((kind <> 'transfer_out'::text) OR (((available_before)::bigint - available_after) = quantity)) AND ((kind <> 'transfer_in'::text) OR (((available_after)::bigint - available_before) = quantity)))),
    CONSTRAINT movement_transfer_identity CHECK (((kind = ANY (ARRAY['transfer_in'::text, 'transfer_out'::text])) = ((transfer_id IS NOT NULL) OR (shipment_event_id IS NOT NULL)))),
    CONSTRAINT movements_available_after_check CHECK ((available_after >= 0)),
    CONSTRAINT movements_available_before_check CHECK ((available_before >= 0)),
    CONSTRAINT movements_check CHECK (((kind = 'opening'::text) = (available_before IS NULL))),
    CONSTRAINT movements_check1 CHECK (((kind = 'opening'::text) = (previous_unit IS NULL))),
    CONSTRAINT movements_check2 CHECK (((kind = ANY (ARRAY['reserve'::text, 'release'::text, 'consume'::text])) = (order_id IS NOT NULL))),
    CONSTRAINT movements_check4 CHECK (((origin <> 'legacy_baseline'::text) OR (kind = 'opening'::text))),
    CONSTRAINT movements_check5 CHECK (((kind = 'opening'::text) OR (kind = 'unit_recount'::text) OR (previous_unit = unit))),
    CONSTRAINT movements_check6 CHECK (((kind <> 'unit_recount'::text) OR (previous_unit <> unit))),
    CONSTRAINT movements_check7 CHECK (((kind <> 'reserve'::text) OR (((available_before)::bigint - available_after) = quantity))),
    CONSTRAINT movements_check8 CHECK (((kind <> 'release'::text) OR (((available_after)::bigint - available_before) = quantity))),
    CONSTRAINT movements_check9 CHECK (((kind <> 'consume'::text) OR (available_after = available_before))),
    CONSTRAINT movements_kind_check CHECK ((kind = ANY (ARRAY['opening'::text, 'recount'::text, 'unit_recount'::text, 'reserve'::text, 'release'::text, 'consume'::text, 'transfer_in'::text, 'transfer_out'::text, 'receive'::text, 'assembly_in'::text, 'assembly_out'::text]))),
    CONSTRAINT movements_origin_check CHECK ((origin = ANY (ARRAY['legacy_baseline'::text, 'native'::text]))),
    CONSTRAINT movements_quantity_check CHECK ((quantity > 0)),
    CONSTRAINT movements_unit_check CHECK (((char_length(unit) >= 1) AND (char_length(unit) <= 40)))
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

CREATE TABLE inventory.shipment_lot_balances (
    shipment_id uuid NOT NULL,
    lot_id uuid NOT NULL,
    quantity integer NOT NULL,
    CONSTRAINT shipment_lot_balances_quantity_check CHECK ((quantity >= 0))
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

CREATE TABLE inventory.stock_receipts (
    request_id uuid NOT NULL,
    actor_id bigint NOT NULL,
    store_id bigint NOT NULL,
    offer_id bigint NOT NULL,
    stock_id uuid NOT NULL,
    reference text NOT NULL,
    quantity integer NOT NULL,
    receipt jsonb NOT NULL,
    recorded_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT stock_receipts_quantity_check CHECK ((quantity > 0)),
    CONSTRAINT stock_receipts_reference_check CHECK (((char_length(reference) >= 1) AND (char_length(reference) <= 120) AND (reference = btrim(reference)) AND (reference !~ '[[:cntrl:]]'::text)))
);

CREATE TABLE inventory.stock_shipment_events (
    request_id uuid NOT NULL,
    shipment_id uuid NOT NULL,
    actor_id bigint NOT NULL,
    intent jsonb NOT NULL,
    result jsonb NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL
);

ALTER TABLE inventory.branch_transfers ALTER COLUMN sequence_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME inventory.branch_transfers_sequence_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

ALTER TABLE inventory.movements ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME inventory.movements_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);
