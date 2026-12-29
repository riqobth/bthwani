-- +goose Up
-- The order lock serializes these changes with hold and release commands.
-- Evidence is inserted within the owning operation's transaction.
-- +goose StatementBegin
CREATE FUNCTION commerce.guard_order_safety_item_change() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE target bigint;
BEGIN
 IF TG_TABLE_NAME='order_item_removal_decisions' THEN
  IF NOT NEW.accepted THEN RETURN NEW; END IF;
  SELECT order_id INTO target FROM commerce.order_item_removal_proposals WHERE id=NEW.proposal_id;
 ELSE
  target:=NEW.order_id;
 END IF;
 PERFORM 1 FROM commerce.orders WHERE id=target FOR UPDATE;
 IF commerce.order_safety_active(target) THEN
  RAISE EXCEPTION 'order is under safety hold' USING ERRCODE='BS002';
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.guard_order_safety_item_change() FROM PUBLIC;
