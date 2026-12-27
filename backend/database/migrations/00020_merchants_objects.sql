-- +goose Up
CREATE TABLE merchants.merchants (
    id bigint NOT NULL,
    person_id bigint NOT NULL,
    state text NOT NULL,
    CONSTRAINT merchants_state_check CHECK ((state = ANY (ARRAY['pending'::text, 'active'::text, 'suspended'::text])))
);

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
    legacy_marketplace_eligible boolean,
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

CREATE VIEW merchants.direct_stores AS
 SELECT s.id,
    s.name,
    d.city,
    d.address,
    COALESCE(sc.name_ar, ''::text) AS activity,
    a.accepting_orders,
    a.pause_reason,
    a.pickup_enabled,
    a.delivery_enabled,
    a.schedule_enabled,
    merchants.store_schedule_open(a.store_id, now()) AS open_now,
    'Asia/Aden'::text AS time_zone,
    a.weekly_hours,
    COALESCE(( SELECT jsonb_agg(jsonb_build_object('cityId', c.id, 'countryCode', c.country_code, 'cityName', c.name, 'serviceAreaId', sa.id, 'serviceAreaName', sa.name) ORDER BY c.country_code, (lower(c.name)), c.id, (lower(sa.name)), sa.id) AS jsonb_agg
           FROM ((merchants.store_service_areas ssa
             JOIN geography.service_areas sa ON (((sa.id = ssa.service_area_id) AND sa.active)))
             JOIN geography.cities c ON (((c.id = sa.city_id) AND c.active)))
          WHERE (ssa.store_id = s.id)), '[]'::jsonb) AS service_areas,
    a.store_delivery_enabled,
    a.platform_delivery_enabled,
    d.category_id
   FROM (((((merchants.store_drafts d
     JOIN merchants.stores s ON ((s.id = d.store_id)))
     JOIN merchants.store_owners o ON ((o.store_id = s.id)))
     JOIN merchants.merchants m ON (((m.id = o.merchant_id) AND (m.state = 'active'::text))))
     JOIN merchants.store_availability a ON ((a.store_id = s.id)))
     LEFT JOIN merchants.discovery_categories sc ON ((sc.id = d.category_id)))
  WHERE (d.stage = 'published'::text);

CREATE VIEW merchants.published_stores AS
 SELECT p.id,
    p.name,
    p.city,
    p.address,
    p.activity,
    p.accepting_orders,
    p.pause_reason,
    p.pickup_enabled,
    p.delivery_enabled,
    p.schedule_enabled,
    p.open_now,
    p.time_zone,
    p.weekly_hours,
    p.service_areas,
    p.store_delivery_enabled,
    p.platform_delivery_enabled,
    p.category_id
   FROM (merchants.direct_stores p
     JOIN merchants.store_drafts d ON ((d.store_id = p.id)))
  WHERE (d.marketplace_consent IS TRUE);
