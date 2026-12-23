-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION merchants.preview_store_area(subject uuid,target bigint,area bigint,proposed bigint[])
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE saved_revision bigint; active boolean; covered boolean; valid boolean;
BEGIN
 SELECT revision INTO saved_revision FROM merchants.owner_availability
 WHERE provider_subject=subject AND store_id=target;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF area IS NULL OR area<1 OR area>9007199254740991 OR NOT merchants.valid_service_area_ids(proposed)
 THEN RETURN '400'::jsonb; END IF;
 SELECT EXISTS(SELECT FROM geography.active_service_areas WHERE service_area_id=area) INTO active;
 SELECT EXISTS(SELECT FROM merchants.store_service_areas s
  JOIN geography.active_service_areas a ON a.service_area_id=s.service_area_id
  WHERE s.store_id=target AND s.service_area_id=area) INTO covered;
 SELECT count(*)=cardinality(proposed) INTO valid
 FROM geography.active_service_areas WHERE service_area_id=ANY(proposed);
 RETURN jsonb_build_object('areaActive',active,'savedCovered',covered,
  'proposedCovered',active AND area=ANY(proposed),'proposalValid',valid,'revision',saved_revision::text);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.preview_store_area(uuid,bigint,bigint,bigint[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION merchants.preview_store_area(uuid,bigint,bigint,bigint[]) TO scope_runtime;
-- +goose Down
DROP FUNCTION merchants.preview_store_area(uuid,bigint,bigint,bigint[]);
