-- +goose Up
-- Checkout already locks the payer while reserving first-order offers.
-- Completion must use the same lock before making a purchase eligible history.
-- +goose StatementBegin
CREATE FUNCTION commerce.serialize_first_order_completion() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF NEW.status='completed' AND OLD.status IS DISTINCT FROM NEW.status THEN
  PERFORM 1 FROM identity.people WHERE id=NEW.customer_person_id FOR UPDATE;
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.serialize_first_order_completion() FROM PUBLIC;
