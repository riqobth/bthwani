-- +goose Up
-- Public read-only projection of active cities and their platform operating hours.
-- Follows the same least-privilege view pattern as geography.active_service_areas
-- so scope_runtime never needs direct SELECT on geography.cities.
CREATE VIEW geography.public_city_operating_hours AS
SELECT c.id AS city_id,
       c.country_code,
       c.name AS city_name,
       COALESCE(h.schedule_enabled, false) AS schedule_enabled,
       geography.city_platform_open(c.id, now()) AS open_now,
       COALESCE(h.weekly_hours, '[[],[],[],[],[],[],[]]'::jsonb) AS weekly_hours,
       COALESCE(h.revision, 1)::bigint AS revision
FROM geography.cities c
LEFT JOIN geography.city_operating_hours h ON h.city_id = c.id
WHERE c.active = true;
REVOKE ALL ON geography.public_city_operating_hours FROM PUBLIC;
GRANT SELECT ON geography.public_city_operating_hours TO scope_runtime;

-- +goose Down
DROP VIEW IF EXISTS geography.public_city_operating_hours;
