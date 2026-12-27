-- +goose Up

CREATE TABLE fulfillment.vehicle_fuel_reports (
    id bigint NOT NULL,
    request_id uuid NOT NULL,
    operator_person_id bigint NOT NULL,
    captain_person_id bigint NOT NULL,
    vehicle_revision bigint NOT NULL,
    vehicle_type text NOT NULL,
    plate_number text NOT NULL,
    make_model text NOT NULL,
    fuel_type text NOT NULL,
    volume_ml bigint NOT NULL,
    odometer_km bigint NOT NULL,
    fueled_on date NOT NULL,
    reference text NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT vehicle_fuel_reports_fuel_type_check CHECK ((fuel_type = ANY (ARRAY['petrol'::text, 'diesel'::text, 'other'::text]))),
    CONSTRAINT vehicle_fuel_reports_odometer_km_check CHECK (((odometer_km >= 0) AND (odometer_km <= 10000000))),
    CONSTRAINT vehicle_fuel_reports_reference_check CHECK (((char_length(reference) >= 1) AND (char_length(reference) <= 120) AND (reference = btrim(reference)) AND (reference !~ '[[:cntrl:]]'::text))),
    CONSTRAINT vehicle_fuel_reports_vehicle_revision_check CHECK ((vehicle_revision > 0)),
    CONSTRAINT vehicle_fuel_reports_vehicle_type_check CHECK ((vehicle_type = ANY (ARRAY['bicycle'::text, 'motorcycle'::text, 'car'::text, 'van'::text]))),
    CONSTRAINT vehicle_fuel_reports_volume_ml_check CHECK (((volume_ml >= 1) AND (volume_ml <= 1000000000)))
);

CREATE TABLE fulfillment.vehicle_inspection_reports (
    id bigint NOT NULL,
    captain_person_id bigint NOT NULL,
    request_id uuid NOT NULL,
    vehicle_revision bigint NOT NULL,
    vehicle_type text NOT NULL,
    plate_number text NOT NULL,
    make_model text NOT NULL,
    findings text NOT NULL,
    notes text NOT NULL,
    reported_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT vehicle_inspection_reports_check CHECK (((char_length(notes) <= 500) AND ((findings <> 'reported'::text) OR (notes <> ''::text)))),
    CONSTRAINT vehicle_inspection_reports_findings_check CHECK ((findings = ANY (ARRAY['none'::text, 'reported'::text]))),
    CONSTRAINT vehicle_inspection_reports_vehicle_revision_check CHECK ((vehicle_revision > 0)),
    CONSTRAINT vehicle_inspection_reports_vehicle_type_check CHECK ((vehicle_type = ANY (ARRAY['bicycle'::text, 'motorcycle'::text, 'car'::text, 'van'::text])))
);

CREATE TABLE fulfillment.vehicle_safety_holds (
    id bigint NOT NULL,
    captain_person_id bigint NOT NULL,
    place_request_id uuid NOT NULL,
    placed_by_operator_id bigint NOT NULL,
    placed_vehicle_revision bigint NOT NULL,
    vehicle_type text NOT NULL,
    plate_number text NOT NULL,
    make_model text NOT NULL,
    reason text NOT NULL,
    return_conditions text NOT NULL,
    placed_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    release_request_id uuid,
    released_by_operator_id bigint,
    released_vehicle_revision bigint,
    release_note text,
    released_at timestamp with time zone,
    CONSTRAINT vehicle_safety_holds_check CHECK ((((released_at IS NULL) = (release_request_id IS NULL)) AND ((released_at IS NULL) = (released_by_operator_id IS NULL)) AND ((released_at IS NULL) = (released_vehicle_revision IS NULL)) AND ((released_at IS NULL) = (release_note IS NULL)))),
    CONSTRAINT vehicle_safety_holds_placed_vehicle_revision_check CHECK ((placed_vehicle_revision > 0)),
    CONSTRAINT vehicle_safety_holds_reason_check CHECK (((char_length(reason) >= 1) AND (char_length(reason) <= 500) AND (reason = btrim(reason)) AND (reason !~ '[[:cntrl:]]'::text))),
    CONSTRAINT vehicle_safety_holds_release_note_check CHECK (((release_note IS NULL) OR ((char_length(release_note) >= 1) AND (char_length(release_note) <= 500) AND (release_note = btrim(release_note)) AND (release_note !~ '[[:cntrl:]]'::text)))),
    CONSTRAINT vehicle_safety_holds_released_vehicle_revision_check CHECK (((released_vehicle_revision IS NULL) OR (released_vehicle_revision > 0))),
    CONSTRAINT vehicle_safety_holds_return_conditions_check CHECK (((char_length(return_conditions) >= 1) AND (char_length(return_conditions) <= 500) AND (return_conditions = btrim(return_conditions)) AND (return_conditions !~ '[[:cntrl:]]'::text))),
    CONSTRAINT vehicle_safety_holds_vehicle_type_check CHECK ((vehicle_type = ANY (ARRAY['bicycle'::text, 'motorcycle'::text, 'car'::text, 'van'::text])))
);

CREATE TABLE fulfillment.vehicle_safety_officers (
    person_id bigint NOT NULL,
    active boolean DEFAULT true NOT NULL
);

ALTER TABLE fulfillment.vehicle_fuel_reports ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME fulfillment.vehicle_fuel_reports_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

ALTER TABLE fulfillment.vehicle_inspection_reports ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME fulfillment.vehicle_inspection_reports_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

ALTER TABLE fulfillment.vehicle_safety_holds ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME fulfillment.vehicle_safety_holds_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);
