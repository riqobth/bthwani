-- +goose Up
CREATE VIEW merchants.published_stores AS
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
GRANT SELECT ON TABLE merchants.published_stores TO scope_runtime;

CREATE VIEW merchants.discoverable_stores AS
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
   FROM (merchants.published_stores p
     JOIN merchants.store_drafts d ON ((d.store_id = p.id)))
  WHERE (d.marketplace_consent IS TRUE);
GRANT SELECT ON TABLE merchants.discoverable_stores TO scope_runtime;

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
GRANT SELECT ON TABLE merchants.owner_availability TO scope_runtime;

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
GRANT SELECT ON TABLE merchants.owner_drafts TO scope_runtime;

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
GRANT SELECT ON TABLE merchants.owner_store_publication_settings TO scope_runtime;

CREATE VIEW merchants.owner_marketplace_consent AS
 SELECT provider_subject,
    store_id,
    marketplace_consent,
    consent_revision
   FROM merchants.owner_store_publication_settings;
GRANT SELECT ON TABLE merchants.owner_marketplace_consent TO scope_runtime;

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
GRANT SELECT ON TABLE merchants.owner_store_discovery_locations TO scope_runtime;

CREATE VIEW merchants.public_store_discovery_locations AS
 SELECT s.id,
    p.latitude,
    p.longitude
   FROM ((merchants.published_stores s
     JOIN merchants.store_drafts d ON ((d.store_id = s.id)))
     JOIN merchants.store_discovery_locations p ON (((p.store_id = s.id) AND (p.profile_revision = d.revision))))
  WHERE ((p.latitude IS NOT NULL) AND (p.longitude IS NOT NULL));
GRANT SELECT ON TABLE merchants.public_store_discovery_locations TO scope_runtime;

CREATE VIEW merchants.public_store_publication_dates AS
 SELECT p.id,
    d.published_at
   FROM (merchants.published_stores p
     JOIN merchants.store_drafts d ON ((d.store_id = p.id)))
  WHERE (d.stage = 'published'::text);
GRANT SELECT ON TABLE merchants.public_store_publication_dates TO scope_runtime;

CREATE VIEW merchants.search_indexable_stores AS
 SELECT p.id
   FROM (merchants.published_stores p
     JOIN merchants.store_drafts d ON ((d.store_id = p.id)))
  WHERE d.search_indexing_enabled;
GRANT SELECT ON TABLE merchants.search_indexable_stores TO scope_runtime;
