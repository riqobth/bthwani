-- +goose Up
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
