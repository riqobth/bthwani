-- +goose Up
-- The caller holds the order lock, as do delivery transitions.
-- +goose StatementBegin
CREATE FUNCTION fulfillment.prepare_order_item_change(target_order bigint,cutoff timestamptz,apply_change boolean) RETURNS boolean
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE d fulfillment.deliveries%ROWTYPE;
BEGIN
 SELECT * INTO d FROM fulfillment.deliveries WHERE order_id=target_order FOR UPDATE;
 IF NOT FOUND OR d.stage IN ('withdrawn','assigned','authorized') THEN RETURN true; END IF;
 IF d.stage='offered' AND d.offer_expires_at IS NOT NULL AND d.offer_expires_at<=cutoff THEN
  IF apply_change THEN
   UPDATE fulfillment.deliveries SET stage='withdrawn',offer_expires_at=NULL,target_captain_id=NULL
    WHERE order_id=target_order;
  END IF;
  RETURN true;
 END IF;
 RETURN false;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.prepare_order_item_change(target_order bigint,cutoff timestamptz,apply_change boolean) FROM PUBLIC;
