-- +goose Up

CREATE TABLE fulfillment.registered_vehicles (
    id bigint NOT NULL,
    captain_person_id bigint NOT NULL,
    vehicle_type text NOT NULL,
    plate_number text NOT NULL,
    make_model text NOT NULL,
    color text NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    identity_revision bigint DEFAULT 1 NOT NULL,
    verification_state text DEFAULT 'pending'::text NOT NULL,
    review_note text,
    identity_namespace text,
    identity_reference text,
    canonical_vehicle_id bigint,
    legacy_captain_id bigint,
    legacy_revision bigint,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT registered_vehicles_check CHECK (((identity_namespace IS NULL) = (identity_reference IS NULL))),
    CONSTRAINT registered_vehicles_check1 CHECK (((legacy_captain_id IS NULL) = (legacy_revision IS NULL))),
    CONSTRAINT registered_vehicles_check2 CHECK (((legacy_captain_id IS NULL) OR (legacy_captain_id = captain_person_id))),
    CONSTRAINT registered_vehicles_check3 CHECK (((verification_state = 'duplicate'::text) = (canonical_vehicle_id IS NOT NULL))),
    CONSTRAINT registered_vehicles_check4 CHECK (((canonical_vehicle_id IS NULL) OR (canonical_vehicle_id <> id))),
    CONSTRAINT registered_vehicles_check5 CHECK (((verification_state <> 'verified'::text) OR (identity_reference IS NOT NULL))),
    CONSTRAINT registered_vehicles_color_check CHECK (((color = btrim(color)) AND ((char_length(color) >= 1) AND (char_length(color) <= 40)) AND (color !~ '[[:cntrl:]]'::text))),
    CONSTRAINT registered_vehicles_identity_reference_check CHECK ((identity_reference ~ '^[A-Z0-9]{1,160}$'::text)),
    CONSTRAINT registered_vehicles_identity_revision_check CHECK ((identity_revision > 0)),
    CONSTRAINT registered_vehicles_make_model_check CHECK (((make_model = btrim(make_model)) AND ((char_length(make_model) >= 1) AND (char_length(make_model) <= 80)) AND (make_model !~ '[[:cntrl:]]'::text))),
    CONSTRAINT registered_vehicles_plate_number_check CHECK (((plate_number = btrim(plate_number)) AND ((char_length(plate_number) >= 1) AND (char_length(plate_number) <= 32)) AND (plate_number !~ '[[:cntrl:]]'::text))),
    CONSTRAINT registered_vehicles_review_note_check CHECK (((review_note IS NULL) OR ((char_length(review_note) >= 1) AND (char_length(review_note) <= 240) AND (review_note !~ '[[:cntrl:]]'::text)))),
    CONSTRAINT registered_vehicles_revision_check CHECK ((revision > 0)),
    CONSTRAINT registered_vehicles_vehicle_type_check CHECK ((vehicle_type = ANY (ARRAY['bicycle'::text, 'motorcycle'::text, 'car'::text, 'van'::text]))),
    CONSTRAINT registered_vehicles_verification_state_check CHECK ((verification_state = ANY (ARRAY['pending'::text, 'verified'::text, 'rejected'::text, 'duplicate'::text])))
);

CREATE TABLE fulfillment.vehicle_registry_history (
    id bigint NOT NULL,
    vehicle_id bigint NOT NULL,
    revision bigint NOT NULL,
    snapshot jsonb NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL
);

CREATE TABLE fulfillment.vehicle_identity_authorities (
    namespace text NOT NULL,
    label text NOT NULL,
    active boolean DEFAULT true NOT NULL,
    CONSTRAINT vehicle_identity_authorities_label_check CHECK (((char_length(label) >= 1) AND (char_length(label) <= 120) AND (label !~ '[[:cntrl:]]'::text))),
    CONSTRAINT vehicle_identity_authorities_namespace_check CHECK ((namespace ~ '^[a-z][a-z0-9_]{0,79}$'::text))
);

CREATE TABLE fulfillment.vehicle_registry_commands (
    actor_id bigint NOT NULL,
    request_id uuid NOT NULL,
    command jsonb NOT NULL,
    result jsonb NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT vehicle_registry_commands_request_id_check CHECK ((request_id <> '00000000-0000-0000-0000-000000000000'::uuid))
);

CREATE TABLE fulfillment.vehicle_registry_reviewers (
    person_id bigint NOT NULL,
    active boolean DEFAULT true NOT NULL
);

CREATE TABLE fulfillment.vehicle_registry_selections (
    captain_person_id bigint NOT NULL,
    vehicle_id bigint,
    revision bigint NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT vehicle_registry_selections_revision_check CHECK ((revision > 0))
);

ALTER TABLE fulfillment.registered_vehicles ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME fulfillment.registered_vehicles_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

ALTER TABLE fulfillment.vehicle_registry_history ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME fulfillment.vehicle_registry_history_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);
