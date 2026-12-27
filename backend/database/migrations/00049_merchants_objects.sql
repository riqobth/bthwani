-- +goose Up
CREATE TABLE merchants.store_branches (
    store_id bigint NOT NULL,
    id uuid NOT NULL,
    name text NOT NULL,
    address text NOT NULL,
    service_area_id bigint NOT NULL,
    enabled boolean NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    pickup_public boolean DEFAULT false NOT NULL,
    CONSTRAINT store_branches_address_check CHECK (((char_length(address) >= 1) AND (char_length(address) <= 240) AND (address = btrim(address)) AND (address !~ '[[:cntrl:]]'::text))),
    CONSTRAINT store_branches_id_check CHECK ((id <> '00000000-0000-0000-0000-000000000000'::uuid)),
    CONSTRAINT store_branches_name_check CHECK (((char_length(name) >= 1) AND (char_length(name) <= 100) AND (name = btrim(name)) AND (name !~ '[[:cntrl:]]'::text))),
    CONSTRAINT store_branches_revision_check CHECK ((revision > 0))
);

CREATE VIEW merchants.available_pickup_branches AS
 SELECT b.store_id,
    b.id,
    jsonb_build_object('branchId', b.id, 'revision', (b.revision)::text, 'name', b.name, 'address', b.address, 'cityName', c.name, 'serviceAreaName', sa.name) AS location
   FROM ((merchants.store_branches b
     JOIN geography.service_areas sa ON ((sa.id = b.service_area_id)))
     JOIN geography.cities c ON ((c.id = sa.city_id)))
  WHERE merchants.branch_pickup_listed(b.enabled, b.pickup_public, (sa.active AND c.active));

CREATE VIEW merchants.branch_directory AS
 SELECT b.store_id,
    b.id,
    jsonb_build_object('id', b.id, 'storeId', b.store_id, 'name', b.name, 'address', b.address, 'serviceAreaId', b.service_area_id, 'serviceAreaName', sa.name, 'cityName', c.name, 'enabled', b.enabled, 'pickupPublic', b.pickup_public, 'areaActive', (sa.active AND c.active), 'revision', (b.revision)::text) AS detail
   FROM ((merchants.store_branches b
     JOIN geography.service_areas sa ON ((sa.id = b.service_area_id)))
     JOIN geography.cities c ON ((c.id = sa.city_id)));

ALTER TABLE merchants.discovery_categories ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME merchants.discovery_categories_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE merchants.discovery_category_creations (
    request_id uuid NOT NULL,
    actor uuid NOT NULL,
    payload jsonb NOT NULL,
    receipt jsonb NOT NULL
);

CREATE TABLE merchants.discovery_category_events (
    id bigint NOT NULL,
    category_id bigint NOT NULL,
    actor uuid NOT NULL,
    store_id bigint,
    previous jsonb,
    current_value jsonb NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL
);

ALTER TABLE merchants.discovery_category_events ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME merchants.discovery_category_events_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE SEQUENCE merchants.merchant_id_seq
    START WITH 1000
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

CREATE TABLE merchants.store_schedule_closures (
    store_id bigint NOT NULL,
    local_date date NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE VIEW merchants.owner_availability AS
 SELECT l.provider_subject,
    a.store_id,
    a.accepting_orders,
    a.pause_reason,
    a.revision,
    a.pickup_enabled,
    a.delivery_enabled,
    a.schedule_enabled,
        CASE
            WHEN a.schedule_enabled THEN merchants.store_schedule_open(a.store_id, now())
            ELSE true
        END AS open_now,
    'Asia/Aden'::text AS time_zone,
    a.weekly_hours,
    COALESCE(( SELECT jsonb_agg(to_char((c.local_date)::timestamp with time zone, 'YYYY-MM-DD'::text) ORDER BY c.local_date) AS jsonb_agg
           FROM merchants.store_schedule_closures c
          WHERE (c.store_id = a.store_id)), '[]'::jsonb) AS closed_dates,
    COALESCE(( SELECT jsonb_agg(jsonb_build_object('cityId', c.id, 'countryCode', c.country_code, 'cityName', c.name, 'serviceAreaId', sa.id, 'serviceAreaName', sa.name) ORDER BY c.country_code, (lower(c.name)), c.id, (lower(sa.name)), sa.id) AS jsonb_agg
           FROM ((merchants.store_service_areas ssa
             JOIN geography.service_areas sa ON (((sa.id = ssa.service_area_id) AND sa.active)))
             JOIN geography.cities c ON (((c.id = sa.city_id) AND c.active)))
          WHERE (ssa.store_id = a.store_id)), '[]'::jsonb) AS service_areas,
    a.store_delivery_enabled,
    a.platform_delivery_enabled,
    a.platform_city_id,
    a.outside_platform_hours_policy
   FROM ((((merchants.store_availability a
     JOIN merchants.store_owners o ON ((o.store_id = a.store_id)))
     JOIN merchants.merchants m ON (((m.id = o.merchant_id) AND (m.state = 'active'::text))))
     JOIN identity.identity_links l ON ((l.person_id = m.person_id)))
     JOIN identity.store_access_grants g ON (((g.store_id = a.store_id) AND (g.person_id = m.person_id) AND (g.revoked_at IS NULL))));

CREATE VIEW merchants.owner_drafts AS
 SELECT l.provider_subject,
    s.id,
    s.name,
    d.city,
    d.address,
    COALESCE(( SELECT discovery_categories.name_ar
           FROM merchants.discovery_categories
          WHERE (discovery_categories.id = d.category_id)), ''::text) AS activity,
    d.stage,
    d.revision,
    d.category_id
   FROM (((((merchants.store_drafts d
     JOIN merchants.stores s ON ((s.id = d.store_id)))
     JOIN merchants.store_owners o ON ((o.store_id = s.id)))
     JOIN merchants.merchants m ON (((m.id = o.merchant_id) AND (m.state = 'active'::text))))
     JOIN identity.identity_links l ON ((l.person_id = m.person_id)))
     JOIN identity.store_access_grants g ON (((g.store_id = s.id) AND (g.person_id = m.person_id) AND (g.revoked_at IS NULL))));

CREATE VIEW merchants.owner_store_publication_settings AS
 SELECT l.provider_subject,
    d.store_id,
    d.marketplace_consent,
    d.consent_revision,
    d.search_indexing_enabled,
    d.search_indexing_revision
   FROM ((((merchants.store_drafts d
     JOIN merchants.store_owners o ON ((o.store_id = d.store_id)))
     JOIN merchants.merchants m ON (((m.id = o.merchant_id) AND (m.state = 'active'::text))))
     JOIN identity.identity_links l ON ((l.person_id = m.person_id)))
     JOIN identity.store_access_grants g ON (((g.person_id = m.person_id) AND (g.store_id = d.store_id) AND (g.revoked_at IS NULL))))
  WHERE (d.stage = ANY (ARRAY['draft'::text, 'submitted'::text, 'published'::text]));

CREATE VIEW merchants.owner_marketplace_consent AS
 SELECT provider_subject,
    store_id,
    marketplace_consent,
    consent_revision
   FROM merchants.owner_store_publication_settings;

CREATE TABLE merchants.store_discovery_locations (
    store_id bigint NOT NULL,
    profile_revision bigint NOT NULL,
    revision bigint NOT NULL,
    latitude double precision,
    longitude double precision,
    CONSTRAINT store_discovery_locations_check CHECK ((((latitude IS NULL) AND (longitude IS NULL)) OR ((latitude IS NOT NULL) AND (longitude IS NOT NULL) AND ((latitude >= ('-90'::integer)::double precision) AND (latitude <= (90)::double precision)) AND ((longitude >= ('-180'::integer)::double precision) AND (longitude <= (180)::double precision))))),
    CONSTRAINT store_discovery_locations_profile_revision_check CHECK ((profile_revision > 0)),
    CONSTRAINT store_discovery_locations_revision_check CHECK ((revision > 0))
);

CREATE VIEW merchants.owner_store_discovery_locations AS
 SELECT l.provider_subject,
    d.store_id,
    d.city,
    d.address,
    d.revision AS profile_revision,
    COALESCE(p.revision, (0)::bigint) AS revision,
    p.latitude,
    p.longitude
   FROM (((((merchants.store_drafts d
     JOIN merchants.store_owners o ON ((o.store_id = d.store_id)))
     JOIN merchants.merchants m ON (((m.id = o.merchant_id) AND (m.state = 'active'::text))))
     JOIN identity.identity_links l ON ((l.person_id = m.person_id)))
     JOIN identity.store_access_grants g ON (((g.person_id = m.person_id) AND (g.store_id = d.store_id) AND (g.revoked_at IS NULL))))
     LEFT JOIN merchants.store_discovery_locations p ON (((p.store_id = d.store_id) AND (p.profile_revision = d.revision))))
  WHERE (d.stage = 'published'::text);

CREATE VIEW merchants.public_store_discovery_locations AS
 SELECT s.id,
    p.latitude,
    p.longitude
   FROM ((merchants.direct_stores s
     JOIN merchants.store_drafts d ON ((d.store_id = s.id)))
     JOIN merchants.store_discovery_locations p ON (((p.store_id = s.id) AND (p.profile_revision = d.revision))))
  WHERE ((p.latitude IS NOT NULL) AND (p.longitude IS NOT NULL));

CREATE VIEW merchants.public_store_publication_dates AS
 SELECT p.id,
    d.published_at
   FROM (merchants.direct_stores p
     JOIN merchants.store_drafts d ON ((d.store_id = p.id)))
  WHERE (d.stage = 'published'::text);

CREATE VIEW merchants.search_indexable_stores AS
 SELECT p.id
   FROM (merchants.direct_stores p
     JOIN merchants.store_drafts d ON ((d.store_id = p.id)))
  WHERE d.search_indexing_enabled;

CREATE TABLE merchants.store_appearance (
    store_id bigint NOT NULL,
    revision bigint NOT NULL,
    draft jsonb NOT NULL,
    state text NOT NULL,
    published_revision bigint,
    CONSTRAINT store_appearance_revision_check CHECK ((revision > 0)),
    CONSTRAINT store_appearance_state_check CHECK ((state = ANY (ARRAY['draft'::text, 'submitted'::text, 'published'::text])))
);

CREATE TABLE merchants.store_appearance_publications (
    store_id bigint NOT NULL,
    revision bigint NOT NULL,
    appearance jsonb NOT NULL,
    actor bigint NOT NULL,
    published_at timestamp with time zone DEFAULT now() NOT NULL,
    global_revision bigint DEFAULT 0 NOT NULL,
    CONSTRAINT store_appearance_publications_global_revision_check CHECK ((global_revision >= 0)),
    CONSTRAINT store_appearance_publications_revision_check CHECK ((revision > 0))
);

CREATE SEQUENCE merchants.store_ids
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    MAXVALUE 9007199254740991
    CACHE 1;

CREATE TABLE merchants.store_media (
    store_id bigint NOT NULL,
    revision bigint NOT NULL,
    draft jsonb NOT NULL,
    state text NOT NULL,
    published_revision bigint,
    CONSTRAINT store_media_revision_check CHECK ((revision > 0)),
    CONSTRAINT store_media_state_check CHECK ((state = ANY (ARRAY['draft'::text, 'submitted'::text, 'published'::text])))
);

CREATE TABLE merchants.store_media_assets (
    store_id bigint NOT NULL,
    kind text NOT NULL,
    digest text NOT NULL,
    image bytea NOT NULL,
    CONSTRAINT store_media_assets_check CHECK ((digest = encode(sha256(image), 'hex'::text))),
    CONSTRAINT store_media_assets_check1 CHECK ((((kind = 'logo'::text) AND (octet_length(image) <= 1100000) AND (SUBSTRING(image FROM 1 FOR 8) = decode('89504e470d0a1a0a'::text, 'hex'::text))) OR ((kind = 'cover'::text) AND (SUBSTRING(image FROM 1 FOR 3) = decode('ffd8ff'::text, 'hex'::text))))),
    CONSTRAINT store_media_assets_digest_check CHECK ((digest ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT store_media_assets_image_check CHECK (((octet_length(image) >= 16) AND (octet_length(image) <= 2097152))),
    CONSTRAINT store_media_assets_kind_check CHECK ((kind = ANY (ARRAY['logo'::text, 'cover'::text])))
);

CREATE TABLE merchants.store_media_attestations (
    store_id bigint NOT NULL,
    revision bigint NOT NULL,
    kind text NOT NULL,
    digest text NOT NULL,
    actor bigint NOT NULL,
    rights_reference text NOT NULL,
    attested_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT store_media_attestations_kind_check CHECK ((kind = ANY (ARRAY['logo'::text, 'cover'::text]))),
    CONSTRAINT store_media_attestations_revision_check CHECK ((revision > 0))
);

CREATE TABLE merchants.store_media_publications (
    store_id bigint NOT NULL,
    revision bigint NOT NULL,
    media jsonb NOT NULL,
    actor bigint NOT NULL,
    published_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT store_media_publications_revision_check CHECK ((revision > 0))
);

ALTER TABLE mobility.rides ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME mobility.rides_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);
