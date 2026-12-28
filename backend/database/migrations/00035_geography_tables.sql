-- +goose Up

CREATE SEQUENCE geography.service_area_ids
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    MAXVALUE 9007199254740991
    CACHE 1;

CREATE SEQUENCE geography.customer_address_ids
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    MAXVALUE 9007199254740991
    CACHE 1;

CREATE SEQUENCE geography.city_ids
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    MAXVALUE 9007199254740991
    CACHE 1;
CREATE TABLE geography.cities (
    id bigint NOT NULL,
    country_code text NOT NULL,
    name text NOT NULL,
    active boolean DEFAULT true NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    created_by bigint NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT cities_country_code_check CHECK ((country_code ~ '^[A-Z]{2}$'::text)),
    CONSTRAINT cities_id_check CHECK (((id >= 1) AND (id <= '9007199254740991'::bigint))),
    CONSTRAINT cities_name_check CHECK (((char_length(name) >= 1) AND (char_length(name) <= 100) AND (btrim(name) = name))),
    CONSTRAINT cities_revision_check CHECK ((revision > 0))
);

CREATE TABLE geography.service_areas (
    id bigint NOT NULL,
    city_id bigint NOT NULL,
    name text NOT NULL,
    active boolean DEFAULT true NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    created_by bigint NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT service_areas_id_check CHECK (((id >= 1) AND (id <= '9007199254740991'::bigint))),
    CONSTRAINT service_areas_name_check CHECK (((char_length(name) >= 1) AND (char_length(name) <= 100) AND (btrim(name) = name))),
    CONSTRAINT service_areas_revision_check CHECK ((revision > 0))
);

CREATE TABLE geography.city_operating_hours (
    city_id bigint NOT NULL,
    schedule_enabled boolean DEFAULT false NOT NULL,
    weekly_hours jsonb DEFAULT '[[], [], [], [], [], [], []]'::jsonb NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_by_subject uuid,
    CONSTRAINT city_operating_hours_revision_check CHECK ((revision >= 1)),
    CONSTRAINT city_operating_hours_weekly_hours_check CHECK (merchants.valid_weekly_hours(weekly_hours))
);

CREATE TABLE geography.customer_addresses (
    id bigint DEFAULT nextval('geography.customer_address_ids'::regclass) NOT NULL,
    person_id bigint NOT NULL,
    label text NOT NULL,
    service_area_id bigint NOT NULL,
    address text NOT NULL,
    recipient_name text NOT NULL,
    is_default boolean DEFAULT false NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    latitude double precision,
    longitude double precision,
    CONSTRAINT customer_address_pin_pair CHECK ((((latitude IS NULL) AND (longitude IS NULL)) OR ((latitude IS NOT NULL) AND (longitude IS NOT NULL) AND ((latitude >= ('-90'::integer)::double precision) AND (latitude <= (90)::double precision)) AND ((longitude >= ('-180'::integer)::double precision) AND (longitude <= (180)::double precision))))),
    CONSTRAINT customer_addresses_address_check CHECK (((char_length(address) >= 1) AND (char_length(address) <= 240) AND (btrim(address) = address) AND (address !~ '[[:cntrl:]]'::text))),
    CONSTRAINT customer_addresses_id_check CHECK (((id >= 1) AND (id <= '9007199254740991'::bigint))),
    CONSTRAINT customer_addresses_label_check CHECK (((char_length(label) >= 1) AND (char_length(label) <= 60) AND (btrim(label) = label) AND (label !~ '[[:cntrl:]]'::text))),
    CONSTRAINT customer_addresses_recipient_name_check CHECK (((char_length(recipient_name) >= 1) AND (char_length(recipient_name) <= 100) AND (btrim(recipient_name) = recipient_name) AND (recipient_name !~ '[[:cntrl:]]'::text))),
    CONSTRAINT customer_addresses_revision_check CHECK ((revision > 0))
);
