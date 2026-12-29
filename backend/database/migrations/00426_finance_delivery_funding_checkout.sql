-- +goose Up
-- Internal checkout seam. NULL means no authorized synthetic exemption sponsor.
-- The transaction lock is held through order capture and coordinates activation.
-- +goose StatementBegin
CREATE FUNCTION finance.checkout_delivery_funding(target_store bigint,curr text) RETURNS jsonb
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result jsonb;
BEGIN
 IF target_store IS NULL OR target_store<1 OR curr IS NULL OR curr !~ '^[A-Z]{3}$' THEN RETURN NULL; END IF;
 PERFORM finance.lock_delivery_funding(target_store,curr);
 SELECT jsonb_build_object('versionId',v.id,'storeId',v.store_id,'currency',v.currency,
  'sponsor',v.sponsor,'scope',v.scope)
 INTO result FROM finance.delivery_funding_activations a
 JOIN finance.delivery_funding_versions v ON v.id=a.version_id
 WHERE v.store_id=target_store AND v.currency=curr ORDER BY a.id DESC LIMIT 1;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.checkout_delivery_funding(target_store bigint,curr text) FROM PUBLIC;
