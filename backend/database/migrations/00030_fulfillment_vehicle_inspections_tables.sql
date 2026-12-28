-- +goose Up

CREATE TABLE fulfillment.vehicle_fuel_reports (
    id bigint NOT NULL,
    request_id uuid NOT NULL,
    operator_person_id bigint NOT NULL,
    captain_person_id bigint NOT NULL,
    vehicle_id bigint NOT NULL,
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
    vehicle_id bigint NOT NULL,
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
