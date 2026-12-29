-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION merchants.public_store_preparation_estimate(store_id bigint) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT merchants.preparation_estimate_json(s.id,e.revision,e.minutes)
 FROM merchants.published_stores s LEFT JOIN LATERAL (
  SELECT revision,minutes FROM merchants.store_preparation_estimates v
  WHERE v.store_id=s.id ORDER BY revision DESC LIMIT 1
 ) e ON true WHERE s.id=public_store_preparation_estimate.store_id;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.public_store_preparation_estimate(store_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.public_store_preparation_estimate(store_id bigint) TO scope_runtime;

-- Checkout uses the same lock as writes, with shared access for concurrent orders.
-- +goose StatementBegin
CREATE FUNCTION merchants.checkout_store_preparation_estimate(store_id bigint) RETURNS jsonb
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE v merchants.store_preparation_estimates%ROWTYPE;
BEGIN
 PERFORM pg_advisory_xact_lock_shared(hashtextextended('bthwani.store-preparation-estimate:'||store_id::text,0));
 SELECT * INTO v FROM merchants.store_preparation_estimates e
 WHERE e.store_id=checkout_store_preparation_estimate.store_id ORDER BY e.revision DESC LIMIT 1;
 RETURN merchants.preparation_estimate_json(store_id,v.revision,v.minutes);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.checkout_store_preparation_estimate(store_id bigint) FROM PUBLIC;
