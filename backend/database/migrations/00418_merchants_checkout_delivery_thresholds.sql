-- +goose Up
-- Lock in the same order as Store threshold writers.
-- +goose StatementBegin
CREATE FUNCTION merchants.checkout_delivery_thresholds(target_store bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE pv bigint; sv bigint;
BEGIN
 PERFORM pg_advisory_xact_lock_shared(hashtextextended('bthwani.delivery-threshold.store:'||target_store::text,0));
 SELECT version INTO pv FROM merchants.delivery_threshold_platform_head WHERE singleton FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Missing delivery threshold platform head'; END IF;
 SELECT max(version) INTO sv FROM merchants.store_delivery_threshold_policies WHERE store_id=target_store;
 RETURN merchants.store_delivery_threshold_json(target_store,sv,pv);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.checkout_delivery_thresholds(target_store bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION merchants.public_delivery_thresholds(target_store bigint) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE pv bigint; sv bigint; state jsonb;
BEGIN
 IF NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=target_store) THEN RETURN '404'::jsonb; END IF;
 SELECT h.version,(SELECT max(p.version) FROM merchants.store_delivery_threshold_policies p
  WHERE p.store_id=target_store) INTO pv,sv
 FROM merchants.delivery_threshold_platform_head h WHERE h.singleton;
 IF NOT FOUND THEN RAISE EXCEPTION 'Missing delivery threshold platform head'; END IF;
 state:=merchants.store_delivery_threshold_json(target_store,sv,pv);
 RETURN jsonb_build_object('storeId',target_store,'version',coalesce(sv,0),'platformVersion',coalesce(pv,0),
  'currency',state->'currency','minimumMinor',state->'effectiveMinimumMinor',
  'freeThresholdMinor',state->'effectiveFreeThresholdMinor','requiresReview',
  (state->'minimumMinor' IS DISTINCT FROM state->'effectiveMinimumMinor' OR
   state->'freeThresholdMinor' IS DISTINCT FROM state->'effectiveFreeThresholdMinor'));
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.public_delivery_thresholds(target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.public_delivery_thresholds(target_store bigint) TO scope_runtime;
