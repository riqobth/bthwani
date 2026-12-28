-- +goose Up

CREATE SEQUENCE merchants.store_ids
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    MAXVALUE 9007199254740991
    CACHE 1;

CREATE SEQUENCE merchants.merchant_id_seq
    START WITH 1000
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;
CREATE TABLE merchants.discovery_categories (
    id bigint NOT NULL,
    name_ar text NOT NULL,
    destination text NOT NULL,
    icon text NOT NULL,
    sort_order integer NOT NULL,
    active boolean DEFAULT true NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    CONSTRAINT discovery_categories_destination_check CHECK ((destination = ANY (ARRAY['stores'::text, 'parcels'::text, 'rides'::text, 'shopping'::text]))),
    CONSTRAINT discovery_categories_icon_check CHECK (((icon = ANY (ARRAY['grid'::text, 'shopping-bag'::text, 'shopping-cart'::text, 'coffee'::text, 'heart'::text, 'smartphone'::text, 'home'::text, 'droplet'::text, 'book'::text, 'package'::text, 'briefcase'::text, 'gift'::text, 'truck'::text, 'map'::text, 'plus-circle'::text, 'sun'::text, 'monitor'::text, 'shirt'::text, 'star'::text, 'tool'::text, 'layers'::text, 'music'::text, 'camera'::text, 'tag'::text, 'restaurant'::text, 'produce'::text, 'meat'::text, 'pharmacy'::text, 'bakery'::text, 'perfume'::text, 'clothing'::text, 'electronics'::text, 'groceries'::text, 'stationery'::text, 'household'::text, 'parcel'::text, 'ride'::text, 'cleaning'::text, 'accessories'::text, 'honey'::text])) OR (icon ~ '^image:[0-9a-f]{64}$'::text))),
    CONSTRAINT discovery_categories_name_ar_check CHECK (((char_length(name_ar) >= 1) AND (char_length(name_ar) <= 80) AND (name_ar = btrim(name_ar)))),
    CONSTRAINT discovery_categories_revision_check CHECK ((revision > 0)),
    CONSTRAINT discovery_categories_sort_order_check CHECK (((sort_order >= 0) AND (sort_order <= 10000)))
);

CREATE TABLE merchants.merchants (
    id bigint NOT NULL,
    person_id bigint NOT NULL,
    state text NOT NULL,
    CONSTRAINT merchants_state_check CHECK ((state = ANY (ARRAY['pending'::text, 'active'::text, 'suspended'::text])))
);
GRANT SELECT ON TABLE merchants.merchants TO scope_runtime;

CREATE TABLE merchants.store_availability (
    store_id bigint NOT NULL,
    accepting_orders boolean DEFAULT true NOT NULL,
    pause_reason text DEFAULT ''::text NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    pickup_enabled boolean DEFAULT true NOT NULL,
    delivery_enabled boolean DEFAULT true NOT NULL,
    schedule_enabled boolean DEFAULT false NOT NULL,
    weekly_hours jsonb DEFAULT '[[], [], [], [], [], [], []]'::jsonb NOT NULL,
    store_delivery_enabled boolean DEFAULT true NOT NULL,
    platform_delivery_enabled boolean DEFAULT true NOT NULL,
    outside_platform_hours_policy text DEFAULT 'delivery_only'::text NOT NULL,
    platform_city_id bigint,
    CONSTRAINT store_availability_check CHECK (((char_length(pause_reason) <= 200) AND (btrim(pause_reason) = pause_reason) AND ((NOT accepting_orders) OR (pause_reason = ''::text)))),
    CONSTRAINT store_availability_delivery_source_check CHECK (((NOT delivery_enabled) OR store_delivery_enabled OR platform_delivery_enabled)),
    CONSTRAINT store_availability_outside_platform_hours_policy_check CHECK ((outside_platform_hours_policy = ANY (ARRAY['delivery_only'::text, 'all_orders'::text]))),
    CONSTRAINT store_availability_revision_check CHECK ((revision >= 1)),
    CONSTRAINT store_availability_service_method_check CHECK ((pickup_enabled OR delivery_enabled)),
    CONSTRAINT store_availability_weekly_hours_check CHECK (merchants.valid_weekly_hours(weekly_hours)),
    CONSTRAINT store_platform_city_safe_id CHECK (((platform_city_id >= 1) AND (platform_city_id <= '9007199254740991'::bigint)))
);

CREATE TABLE merchants.store_drafts (
    store_id bigint NOT NULL,
    request_id uuid NOT NULL,
    original_name text NOT NULL,
    city text DEFAULT ''::text NOT NULL,
    address text DEFAULT ''::text NOT NULL,
    stage text DEFAULT 'draft'::text NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    review_note text DEFAULT ''::text NOT NULL,
    published_at timestamp with time zone,
    marketplace_consent boolean,
    consent_revision bigint DEFAULT 1 NOT NULL,
    search_indexing_enabled boolean DEFAULT false NOT NULL,
    search_indexing_revision bigint DEFAULT 1 NOT NULL,
    category_id bigint,
    CONSTRAINT published_stage_has_timestamp CHECK (((stage = 'published'::text) = (published_at IS NOT NULL))),
    CONSTRAINT store_drafts_address_check CHECK ((char_length(address) <= 240)),
    CONSTRAINT store_drafts_city_check CHECK ((char_length(city) <= 80)),
    CONSTRAINT store_drafts_consent_revision_check CHECK ((consent_revision > 0)),
    CONSTRAINT store_drafts_original_name_check CHECK (((char_length(original_name) >= 1) AND (char_length(original_name) <= 100))),
    CONSTRAINT store_drafts_review_note_check CHECK ((char_length(review_note) <= 240)),
    CONSTRAINT store_drafts_revision_check CHECK ((revision > 0)),
    CONSTRAINT store_drafts_search_indexing_revision_check CHECK ((search_indexing_revision > 0)),
    CONSTRAINT store_drafts_stage_check CHECK ((stage = ANY (ARRAY['draft'::text, 'submitted'::text, 'published'::text]))),
    CONSTRAINT submitted_profile_complete CHECK (((stage = 'draft'::text) OR ((btrim(city) <> ''::text) AND (btrim(address) <> ''::text))))
);

CREATE TABLE merchants.store_owners (
    store_id bigint NOT NULL,
    merchant_id bigint NOT NULL
);
GRANT SELECT ON TABLE merchants.store_owners TO scope_runtime;

CREATE TABLE merchants.store_service_areas (
    store_id bigint NOT NULL,
    service_area_id bigint NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE merchants.stores (
    id bigint NOT NULL,
    name text NOT NULL,
    CONSTRAINT store_id_js_safe CHECK (((id >= 1) AND (id <= '9007199254740991'::bigint))),
    CONSTRAINT store_name_nonempty CHECK ((char_length(name) > 0))
);
GRANT SELECT ON TABLE merchants.stores TO scope_runtime;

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

CREATE TABLE merchants.store_schedule_closures (
    store_id bigint NOT NULL,
    local_date date NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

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

ALTER TABLE merchants.discovery_categories ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME merchants.discovery_categories_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

ALTER TABLE merchants.discovery_category_events ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME merchants.discovery_category_events_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);
