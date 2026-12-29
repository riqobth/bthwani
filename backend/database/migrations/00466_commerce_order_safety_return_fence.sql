-- +goose Up
-- A returned order needs a separate financial and Support decision.
-- Ordinary safety release cannot certify a new delivery or settlement.
-- +goose StatementBegin
CREATE FUNCTION commerce.guard_returned_order_safety_release() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF NEW.action='release' AND EXISTS(SELECT FROM fulfillment.store_custody_return_events e
  WHERE e.order_id=NEW.order_id AND e.action='request') THEN
  RAISE EXCEPTION 'custody return requires separate review' USING ERRCODE='BS002';
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.guard_returned_order_safety_release() FROM PUBLIC;
