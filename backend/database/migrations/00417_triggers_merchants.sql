-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION merchants.keep_delivery_threshold_policy() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 RAISE EXCEPTION 'Delivery threshold policy history is immutable' USING ERRCODE='55000';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.keep_delivery_threshold_policy() FROM PUBLIC;
CREATE TRIGGER immutable_delivery_threshold_platform_policies BEFORE UPDATE OR DELETE
 ON merchants.delivery_threshold_platform_policies FOR EACH ROW EXECUTE FUNCTION merchants.keep_delivery_threshold_policy();
CREATE TRIGGER immutable_store_delivery_threshold_policies BEFORE UPDATE OR DELETE
 ON merchants.store_delivery_threshold_policies FOR EACH ROW EXECUTE FUNCTION merchants.keep_delivery_threshold_policy();
