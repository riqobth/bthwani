-- +goose Up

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

ALTER TABLE inventory.branch_transfers ALTER COLUMN sequence_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME inventory.branch_transfers_sequence_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);
