-- +goose Up
CREATE VIEW operators.store_discovery_locations AS
 SELECT d.store_id,d.city,d.address,d.revision AS profile_revision,
  coalesce(p.revision,0)::bigint AS revision,p.latitude,p.longitude,p.pending_latitude,p.pending_longitude
 FROM merchants.store_drafts d
 LEFT JOIN merchants.store_discovery_locations p ON p.store_id=d.store_id AND p.profile_revision=d.revision
 WHERE d.stage='published';
GRANT SELECT ON TABLE operators.store_discovery_locations TO scope_runtime;
