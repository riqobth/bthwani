-- +goose Up

CREATE TABLE fulfillment.live_locations (
    order_id bigint NOT NULL,
    captain_id bigint NOT NULL,
    latitude double precision NOT NULL,
    longitude double precision NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT live_locations_latitude_check CHECK (((latitude >= ('-90'::integer)::double precision) AND (latitude <= (90)::double precision))),
    CONSTRAINT live_locations_longitude_check CHECK (((longitude >= ('-180'::integer)::double precision) AND (longitude <= (180)::double precision)))
);

CREATE TABLE fulfillment.location_session_revocations (
    order_id bigint NOT NULL,
    captain_id bigint NOT NULL,
    session_id uuid NOT NULL
);

CREATE TABLE fulfillment.location_sessions (
    order_id bigint NOT NULL,
    captain_id bigint NOT NULL,
    session_id uuid NOT NULL,
    started_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL
);
