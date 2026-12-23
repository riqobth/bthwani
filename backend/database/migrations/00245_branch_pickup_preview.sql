-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION merchants.branch_pickup_listed(enabled boolean,public_address boolean,area_active boolean)
RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path=pg_catalog AS $$
 SELECT coalesce(enabled AND public_address AND area_active,false);
$$;
-- +goose StatementEnd

CREATE OR REPLACE VIEW merchants.available_pickup_branches AS
 SELECT b.store_id,b.id,jsonb_build_object(
  'branchId',b.id,'revision',b.revision::text,'name',b.name,'address',b.address,
  'cityName',c.name,'serviceAreaName',sa.name) AS location
 FROM merchants.store_branches b
 JOIN geography.service_areas sa ON sa.id=b.service_area_id
 JOIN geography.cities c ON c.id=sa.city_id
 WHERE merchants.branch_pickup_listed(b.enabled,b.pickup_public,sa.active AND c.active);

-- +goose StatementBegin
CREATE FUNCTION merchants.preview_branch_pickup(subject uuid,target bigint,branch uuid,area bigint,enabled boolean,public_address boolean)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE pickup boolean; published boolean; active boolean; listed boolean; revision bigint;
BEGIN
 SELECT pickup_enabled INTO pickup FROM merchants.owner_availability
 WHERE provider_subject=subject AND store_id=target;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF branch IS NULL OR branch='00000000-0000-0000-0000-000000000000'::uuid
  OR area IS NULL OR area<1 OR area>9007199254740991 OR enabled IS NULL OR public_address IS NULL
 THEN RETURN '400'::jsonb; END IF;
 SELECT EXISTS(SELECT FROM merchants.direct_stores WHERE id=target) INTO published;
 SELECT EXISTS(SELECT FROM geography.active_service_areas WHERE service_area_id=area) INTO active;
 SELECT b.revision INTO revision FROM merchants.store_branches b WHERE b.store_id=target AND b.id=branch;
 SELECT EXISTS(SELECT FROM merchants.available_pickup_branches b
  WHERE b.store_id=target AND b.id=branch AND published AND pickup) INTO listed;
 RETURN jsonb_build_object('storePublished',published,'pickupEnabled',pickup,'areaActive',active,
  'savedListed',listed,'proposedListed',published AND pickup AND merchants.branch_pickup_listed(enabled,public_address,active),
  'revision',coalesce(revision,0)::text);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.branch_pickup_listed(boolean,boolean,boolean),
 merchants.preview_branch_pickup(uuid,bigint,uuid,bigint,boolean,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION merchants.preview_branch_pickup(uuid,bigint,uuid,bigint,boolean,boolean) TO scope_runtime;

-- +goose Down
DROP FUNCTION merchants.preview_branch_pickup(uuid,bigint,uuid,bigint,boolean,boolean);
CREATE OR REPLACE VIEW merchants.available_pickup_branches AS
 SELECT b.store_id,b.id,jsonb_build_object(
  'branchId',b.id,'revision',b.revision::text,'name',b.name,'address',b.address,
  'cityName',c.name,'serviceAreaName',sa.name) AS location
 FROM merchants.store_branches b
 JOIN geography.service_areas sa ON sa.id=b.service_area_id AND sa.active
 JOIN geography.cities c ON c.id=sa.city_id AND c.active
 WHERE b.enabled AND b.pickup_public;
DROP FUNCTION merchants.branch_pickup_listed(boolean,boolean,boolean);
