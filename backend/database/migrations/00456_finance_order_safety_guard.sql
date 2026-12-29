-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION finance.guard_order_safety_posting() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF NEW.reference_type IN ('order_hold','order_settle') THEN
  PERFORM 1 FROM commerce.orders WHERE id=NEW.reference_id FOR UPDATE;
  IF commerce.order_safety_active(NEW.reference_id) THEN
   RAISE EXCEPTION 'order is under safety hold' USING ERRCODE='BS002';
  END IF;
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.guard_order_safety_posting() FROM PUBLIC;
