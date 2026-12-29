-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION commerce.require_store_order_eligibility() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 PERFORM merchants.require_store_order_eligibility(NEW.store_id);
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.require_store_order_eligibility() FROM PUBLIC;
