-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION fulfillment.guard_order_safety_progress() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF TG_OP='UPDATE' THEN
 IF NEW.stage IS NOT DISTINCT FROM OLD.stage AND NEW.target_captain_id IS NOT DISTINCT FROM OLD.target_captain_id
 AND NEW.captain_id IS NOT DISTINCT FROM OLD.captain_id THEN RETURN NEW; END IF;
 END IF;
 IF NEW.stage IN ('offered','assigned','authorized','picked_up','delivered') THEN
 PERFORM 1 FROM commerce.orders WHERE id=NEW.order_id FOR UPDATE;
 IF commerce.order_safety_active(NEW.order_id) THEN
 RAISE EXCEPTION 'order is under safety hold' USING ERRCODE='BS002'; END IF;
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.guard_order_safety_progress() FROM PUBLIC;
