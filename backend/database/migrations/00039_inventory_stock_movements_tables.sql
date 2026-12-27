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

ALTER TABLE inventory.movements ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME inventory.movements_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);
