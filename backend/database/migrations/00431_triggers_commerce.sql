-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION commerce.guard_contact_only_order() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF merchants.checkout_store_contact_only(NEW.store_id) THEN
  RAISE EXCEPTION 'Contact-only Store does not accept orders' USING ERRCODE='BT006';
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.guard_contact_only_order() FROM PUBLIC;
CREATE TRIGGER guard_contact_only_order BEFORE INSERT ON commerce.orders
 FOR EACH ROW EXECUTE FUNCTION commerce.guard_contact_only_order();
