-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION commerce.preserve_order_store_identity() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF NEW.store_id IS DISTINCT FROM OLD.store_id THEN
  RAISE EXCEPTION 'An order cannot move to another Store' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.preserve_order_store_identity() FROM PUBLIC;
