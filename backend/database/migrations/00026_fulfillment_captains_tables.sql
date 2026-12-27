-- +goose Up

CREATE TABLE fulfillment.captain_vehicles (
    captain_person_id bigint NOT NULL,
    vehicle_type text NOT NULL,
    plate_number text NOT NULL,
    make_model text NOT NULL,
    color text NOT NULL,
    verification_state text DEFAULT 'pending'::text NOT NULL,
    review_note text DEFAULT ''::text NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT captain_vehicles_color_check CHECK (((color = btrim(color)) AND ((char_length(color) >= 1) AND (char_length(color) <= 40)) AND (color !~ '[[:cntrl:]]'::text))),
    CONSTRAINT captain_vehicles_make_model_check CHECK (((make_model = btrim(make_model)) AND ((char_length(make_model) >= 1) AND (char_length(make_model) <= 80)) AND (make_model !~ '[[:cntrl:]]'::text))),
    CONSTRAINT captain_vehicles_plate_number_check CHECK (((plate_number = btrim(plate_number)) AND ((char_length(plate_number) >= 1) AND (char_length(plate_number) <= 32)) AND (plate_number !~ '[[:cntrl:]]'::text))),
    CONSTRAINT captain_vehicles_review_note_check CHECK ((char_length(review_note) <= 240)),
    CONSTRAINT captain_vehicles_revision_check CHECK ((revision >= 1)),
    CONSTRAINT captain_vehicles_vehicle_type_check CHECK ((vehicle_type = ANY (ARRAY['bicycle'::text, 'motorcycle'::text, 'car'::text, 'van'::text]))),
    CONSTRAINT captain_vehicles_verification_state_check CHECK ((verification_state = ANY (ARRAY['pending'::text, 'verified'::text, 'rejected'::text])))
);

CREATE TABLE fulfillment.captains (
    person_id bigint NOT NULL,
    active boolean NOT NULL,
    available_until timestamp with time zone,
    availability_revision bigint DEFAULT 1 NOT NULL,
    last_minutes integer,
    application_pending boolean DEFAULT false NOT NULL,
    location_revoked_at timestamp with time zone,
    CONSTRAINT captain_pending_not_active CHECK ((NOT (active AND application_pending))),
    CONSTRAINT captains_availability_revision_check CHECK ((availability_revision > 0)),
    CONSTRAINT captains_last_minutes_check CHECK (((last_minutes >= 0) AND (last_minutes <= 1440))),
    CONSTRAINT finite_availability CHECK (isfinite(available_until))
);

CREATE TABLE fulfillment.memberships (
    person_id bigint NOT NULL,
    store_id bigint NOT NULL,
    active boolean NOT NULL
);

CREATE TABLE fulfillment.captain_maintenance_reminders (
    captain_person_id bigint NOT NULL,
    next_due date,
    revision bigint NOT NULL,
    CONSTRAINT captain_maintenance_reminders_next_due_check CHECK (((next_due IS NULL) OR ((next_due >= '1900-01-01'::date) AND (next_due <= '2090-12-31'::date)))),
    CONSTRAINT captain_maintenance_reminders_revision_check CHECK ((revision > 0))
);
