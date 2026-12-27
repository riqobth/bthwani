-- +goose Up
CREATE VIEW geography.active_service_areas AS
 SELECT c.id AS city_id,
    c.country_code,
    c.name AS city_name,
    a.id AS service_area_id,
    a.name AS service_area_name
   FROM (geography.cities c
     JOIN geography.service_areas a ON ((a.city_id = c.id)))
  WHERE (c.active AND a.active);

CREATE SEQUENCE geography.city_ids
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    MAXVALUE 9007199254740991
    CACHE 1;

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

CREATE SEQUENCE geography.customer_address_ids
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    MAXVALUE 9007199254740991
    CACHE 1;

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

CREATE VIEW geography.customer_saved_addresses AS
 SELECT l.provider_subject,
    ca.id,
    ca.label,
    ca.service_area_id,
    c.id AS city_id,
    c.country_code,
    c.name AS city_name,
    sa.name AS service_area_name,
    (sa.active AND c.active) AS service_area_active,
    ca.address,
    ca.recipient_name,
    ca.is_default,
    ca.revision,
    ca.latitude,
    ca.longitude
   FROM (((geography.customer_addresses ca
     JOIN identity.identity_links l ON ((l.person_id = ca.person_id)))
     JOIN geography.service_areas sa ON ((sa.id = ca.service_area_id)))
     JOIN geography.cities c ON ((c.id = sa.city_id)));

CREATE VIEW geography.operator_service_areas AS
 SELECT c.id AS city_id,
    c.country_code,
    c.name AS city_name,
    c.active AS city_active,
    c.revision AS city_revision,
    a.id AS service_area_id,
    a.name AS service_area_name,
    a.active AS service_area_active,
    a.revision AS service_area_revision
   FROM (geography.cities c
     LEFT JOIN geography.service_areas a ON ((a.city_id = c.id)));

CREATE VIEW geography.public_city_operating_hours AS
 SELECT c.id AS city_id,
    c.country_code,
    c.name AS city_name,
    COALESCE(h.schedule_enabled, false) AS schedule_enabled,
    geography.city_platform_open(c.id, now()) AS open_now,
    COALESCE(h.weekly_hours, '[[], [], [], [], [], [], []]'::jsonb) AS weekly_hours,
    COALESCE(h.revision, (1)::bigint) AS revision
   FROM (geography.cities c
     LEFT JOIN geography.city_operating_hours h ON ((h.city_id = c.id)))
  WHERE (c.active = true);

CREATE SEQUENCE geography.service_area_ids
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    MAXVALUE 9007199254740991
    CACHE 1;
