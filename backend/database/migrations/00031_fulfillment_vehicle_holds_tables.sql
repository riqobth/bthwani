-- +goose Up

CREATE TABLE fulfillment.legacy_vehicle_hold_bindings (
    legacy_hold_id bigint NOT NULL,
    vehicle_id bigint NOT NULL,
    identity_revision bigint NOT NULL,
    note text NOT NULL,
    reconciled_by bigint NOT NULL,
    reconciled_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT legacy_vehicle_hold_bindings_identity_revision_check CHECK ((identity_revision > 0)),
    CONSTRAINT legacy_vehicle_hold_bindings_note_check CHECK (((char_length(note) >= 1) AND (char_length(note) <= 500) AND (note = btrim(note)) AND (note !~ '[[:cntrl:]]'::text)))
);

CREATE TABLE fulfillment.registered_vehicle_holds (
    id bigint NOT NULL,
    vehicle_id bigint NOT NULL,
    identity_revision bigint NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    reason text NOT NULL,
    return_conditions text NOT NULL,
    placed_by bigint NOT NULL,
    placed_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    release_note text,
    released_by bigint,
    released_at timestamp with time zone,
    CONSTRAINT registered_vehicle_holds_check CHECK ((((released_at IS NULL) = (release_note IS NULL)) AND ((released_at IS NULL) = (released_by IS NULL)))),
    CONSTRAINT registered_vehicle_holds_identity_revision_check CHECK ((identity_revision > 0)),
    CONSTRAINT registered_vehicle_holds_reason_check CHECK (((char_length(reason) >= 1) AND (char_length(reason) <= 500) AND (reason = btrim(reason)) AND (reason !~ '[[:cntrl:]]'::text))),
    CONSTRAINT registered_vehicle_holds_release_note_check CHECK (((release_note IS NULL) OR ((char_length(release_note) >= 1) AND (char_length(release_note) <= 500) AND (release_note = btrim(release_note)) AND (release_note !~ '[[:cntrl:]]'::text)))),
    CONSTRAINT registered_vehicle_holds_return_conditions_check CHECK (((char_length(return_conditions) >= 1) AND (char_length(return_conditions) <= 500) AND (return_conditions = btrim(return_conditions)) AND (return_conditions !~ '[[:cntrl:]]'::text))),
    CONSTRAINT registered_vehicle_holds_revision_check CHECK ((revision > 0))
);

ALTER TABLE fulfillment.registered_vehicle_holds ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME fulfillment.registered_vehicle_holds_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);
