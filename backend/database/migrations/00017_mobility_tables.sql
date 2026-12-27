-- +goose Up
CREATE TABLE mobility.rides (
    id bigint NOT NULL,
    customer_person_id bigint NOT NULL,
    captain_person_id bigint,
    pickup_area_id bigint NOT NULL,
    pickup_address text NOT NULL,
    dropoff_area_id bigint NOT NULL,
    dropoff_address text NOT NULL,
    vehicle_class text NOT NULL,
    status text DEFAULT 'requested'::text NOT NULL,
    fare_minor bigint,
    fare_currency text,
    revision bigint DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    request_id uuid,
    pickup_access_note text,
    dropoff_access_note text,
    pickup_latitude double precision,
    pickup_longitude double precision,
    dropoff_latitude double precision,
    dropoff_longitude double precision,
    fare_approved_revision bigint,
    rating smallint,
    reservation_id bigint,
    CONSTRAINT ride_fare_approval_check CHECK (((fare_approved_revision IS NULL) OR ((fare_minor IS NOT NULL) AND (fare_approved_revision > 0) AND (fare_approved_revision <= revision)))),
    CONSTRAINT ride_rating_check CHECK (((rating IS NULL) OR ((status = 'completed'::text) AND ((rating >= 1) AND (rating <= 5))))),
    CONSTRAINT rides_check CHECK (((fare_minor IS NULL) = (fare_currency IS NULL))),
    CONSTRAINT rides_check1 CHECK ((((status = 'requested'::text) AND (captain_person_id IS NULL)) OR ((status = ANY (ARRAY['assigned'::text, 'arrived'::text, 'in_progress'::text, 'completed'::text])) AND (captain_person_id IS NOT NULL)) OR (status = 'cancelled'::text))),
    CONSTRAINT rides_dropoff_access_note_check CHECK (((dropoff_access_note IS NULL) OR ((char_length(dropoff_access_note) >= 1) AND (char_length(dropoff_access_note) <= 160) AND (dropoff_access_note !~ '[[:cntrl:]]'::text)))),
    CONSTRAINT rides_dropoff_address_check CHECK (((dropoff_address = btrim(dropoff_address)) AND ((char_length(dropoff_address) >= 1) AND (char_length(dropoff_address) <= 240)) AND (dropoff_address !~ '[[:cntrl:]]'::text))),
    CONSTRAINT rides_dropoff_pin_check CHECK ((((dropoff_latitude IS NULL) AND (dropoff_longitude IS NULL)) OR ((dropoff_latitude IS NOT NULL) AND (dropoff_longitude IS NOT NULL) AND (dropoff_latitude = dropoff_latitude) AND (dropoff_longitude = dropoff_longitude) AND ((dropoff_latitude >= ('-90'::integer)::double precision) AND (dropoff_latitude <= (90)::double precision)) AND ((dropoff_longitude >= ('-180'::integer)::double precision) AND (dropoff_longitude <= (180)::double precision))))),
    CONSTRAINT rides_fare_currency_check CHECK (((fare_currency IS NULL) OR (fare_currency ~ '^[A-Z]{3}$'::text))),
    CONSTRAINT rides_fare_minor_check CHECK (((fare_minor IS NULL) OR (fare_minor >= 0))),
    CONSTRAINT rides_pickup_access_note_check CHECK (((pickup_access_note IS NULL) OR ((char_length(pickup_access_note) >= 1) AND (char_length(pickup_access_note) <= 160) AND (pickup_access_note !~ '[[:cntrl:]]'::text)))),
    CONSTRAINT rides_pickup_address_check CHECK (((pickup_address = btrim(pickup_address)) AND ((char_length(pickup_address) >= 1) AND (char_length(pickup_address) <= 240)) AND (pickup_address !~ '[[:cntrl:]]'::text))),
    CONSTRAINT rides_pickup_pin_check CHECK ((((pickup_latitude IS NULL) AND (pickup_longitude IS NULL)) OR ((pickup_latitude IS NOT NULL) AND (pickup_longitude IS NOT NULL) AND (pickup_latitude = pickup_latitude) AND (pickup_longitude = pickup_longitude) AND ((pickup_latitude >= ('-90'::integer)::double precision) AND (pickup_latitude <= (90)::double precision)) AND ((pickup_longitude >= ('-180'::integer)::double precision) AND (pickup_longitude <= (180)::double precision))))),
    CONSTRAINT rides_revision_check CHECK ((revision >= 1)),
    CONSTRAINT rides_status_check CHECK ((status = ANY (ARRAY['requested'::text, 'assigned'::text, 'arrived'::text, 'in_progress'::text, 'completed'::text, 'cancelled'::text]))),
    CONSTRAINT rides_vehicle_class_check CHECK ((vehicle_class = ANY (ARRAY['economy'::text, 'comfort'::text, 'motorcycle'::text])))
);

ALTER TABLE mobility.rides ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME mobility.rides_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);
