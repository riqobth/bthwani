-- +goose Up

CREATE TABLE fulfillment.shopping_groups (
    id bigint NOT NULL,
    captain_person_id bigint NOT NULL,
    vehicle_id bigint NOT NULL,
    selection_revision bigint NOT NULL,
    identity_revision bigint NOT NULL,
    selected_by bigint NOT NULL,
    state text DEFAULT 'offered'::text NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    reservation_id bigint,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT shopping_groups_check CHECK (((state = ANY (ARRAY['accepted'::text, 'closed'::text])) = (reservation_id IS NOT NULL))),
    CONSTRAINT shopping_groups_identity_revision_check CHECK ((identity_revision > 0)),
    CONSTRAINT shopping_groups_revision_check CHECK ((revision > 0)),
    CONSTRAINT shopping_groups_selection_revision_check CHECK ((selection_revision > 0)),
    CONSTRAINT shopping_groups_state_check CHECK ((state = ANY (ARRAY['offered'::text, 'accepted'::text, 'closed'::text, 'cancelled'::text, 'declined'::text])))
);

CREATE TABLE fulfillment.shopping_group_commands (
    actor_id bigint NOT NULL,
    request_id uuid NOT NULL,
    operation text NOT NULL,
    input jsonb NOT NULL,
    result jsonb NOT NULL,
    CONSTRAINT shopping_group_commands_request_id_check CHECK ((request_id <> '00000000-0000-0000-0000-000000000000'::uuid))
);

CREATE TABLE fulfillment.shopping_group_events (
    id bigint NOT NULL,
    group_id bigint NOT NULL,
    request_id bigint,
    actor_id bigint NOT NULL,
    action text NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    condition_note text,
    CONSTRAINT shopping_group_events_condition_note_check CHECK (((condition_note IS NULL) OR ((char_length(condition_note) >= 1) AND (char_length(condition_note) <= 500) AND (condition_note = btrim(condition_note)) AND (condition_note !~ '[[:cntrl:]]'::text))))
);

CREATE TABLE fulfillment.shopping_group_items (
    group_id bigint NOT NULL,
    request_id bigint NOT NULL,
    request_revision bigint NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    state text DEFAULT 'offered'::text NOT NULL,
    CONSTRAINT shopping_group_items_request_revision_check CHECK ((request_revision > 0)),
    CONSTRAINT shopping_group_items_revision_check CHECK ((revision > 0)),
    CONSTRAINT shopping_group_items_state_check CHECK ((state = ANY (ARRAY['offered'::text, 'at_hub'::text, 'release_pending'::text, 'in_transit'::text, 'return_pending'::text, 'delivered'::text, 'returned'::text, 'cancelled'::text])))
);

CREATE TABLE fulfillment.shopping_group_proof_commands (
    actor_id bigint NOT NULL,
    command_id uuid NOT NULL,
    proof_digest text NOT NULL
);

CREATE TABLE fulfillment.shopping_group_proofs (
    group_id bigint NOT NULL,
    request_id bigint NOT NULL,
    code text,
    code_digest text NOT NULL,
    retry_after timestamp with time zone,
    confirmed_by bigint,
    confirmed_key uuid,
    confirmed_at timestamp with time zone,
    CONSTRAINT shopping_group_proofs_check CHECK ((((confirmed_at IS NULL) = (confirmed_by IS NULL)) AND ((confirmed_at IS NULL) = (confirmed_key IS NULL)))),
    CONSTRAINT shopping_group_proofs_check1 CHECK (((confirmed_at IS NULL) OR (code IS NULL))),
    CONSTRAINT shopping_group_proofs_code_check CHECK (((code IS NULL) OR (code ~ '^[0-9A-F]{8}$'::text)))
);

CREATE TABLE fulfillment.shopping_legacy_custody (
    request_id bigint NOT NULL,
    old_group text,
    person_id bigint,
    old_state text NOT NULL,
    old_revision bigint NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    resolved_by bigint,
    resolution_note text,
    resolution_kind text,
    resolved_at timestamp with time zone,
    CONSTRAINT shopping_legacy_custody_check CHECK ((((resolved_at IS NULL) = (resolved_by IS NULL)) AND ((resolved_at IS NULL) = (resolution_note IS NULL)) AND ((resolved_at IS NULL) = (resolution_kind IS NULL)))),
    CONSTRAINT shopping_legacy_custody_old_revision_check CHECK ((old_revision > 0)),
    CONSTRAINT shopping_legacy_custody_old_state_check CHECK ((old_state = ANY (ARRAY['grouped_assigned'::text, 'delivered'::text]))),
    CONSTRAINT shopping_legacy_custody_resolution_kind_check CHECK ((resolution_kind = ANY (ARRAY['hub'::text, 'customer'::text])))
);

ALTER TABLE fulfillment.shopping_group_events ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME fulfillment.shopping_group_events_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

ALTER TABLE fulfillment.shopping_groups ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME fulfillment.shopping_groups_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);
