-- +goose Up
CREATE INDEX inventory_replenishment_movements ON inventory.movements(stock_id,kind,recorded_at)
 WHERE kind IN ('opening','unit_recount','consume');
CREATE INDEX inventory_replenishment_purchases ON inventory.purchase_orders(store_id,stock_id);
-- Existing orders cannot be reliably associated with an earlier unit period.
-- Mark them unverified if any unit change has occurred.
ALTER TABLE inventory.purchase_orders ADD COLUMN stock_unit_epoch bigint NOT NULL DEFAULT 0 CHECK(stock_unit_epoch>=-1);
UPDATE inventory.purchase_orders p SET stock_unit_epoch=-1 WHERE EXISTS (
 SELECT FROM inventory.movements m WHERE m.stock_id=p.stock_id AND m.kind='unit_recount');
-- +goose StatementBegin
CREATE FUNCTION inventory.capture_purchase_unit_epoch() RETURNS trigger
LANGUAGE plpgsql SET search_path=pg_catalog AS $$
BEGIN
 PERFORM 1 FROM inventory.stock WHERE id=NEW.stock_id FOR SHARE;
 SELECT coalesce(max(id),0) INTO NEW.stock_unit_epoch FROM inventory.movements
  WHERE stock_id=NEW.stock_id AND kind='unit_recount';
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.capture_purchase_unit_epoch() FROM PUBLIC,scope_runtime;
CREATE TRIGGER purchase_unit_epoch BEFORE INSERT ON inventory.purchase_orders
 FOR EACH ROW EXECUTE FUNCTION inventory.capture_purchase_unit_epoch();
-- +goose StatementBegin
CREATE FUNCTION inventory.replenishment_evidence(subject uuid,target_store bigint,target_offer bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 -- All evidence is read in one statement snapshot, including the current unit.
 WITH root AS (
  SELECT s.* FROM catalog.store_items i JOIN inventory.stock s ON s.id=i.stock_id
  WHERE i.store_id=target_store AND i.id=target_offer AND s.parent_stock_id IS NULL
 ), boundary AS (
  SELECT r.*, (SELECT max(recorded_at) FROM inventory.movements WHERE stock_id=r.id AND kind='unit_recount') AS unit_since,
   (SELECT coalesce(max(id),0) FROM inventory.movements WHERE stock_id=r.id AND kind='unit_recount') AS epoch,
   (SELECT min(recorded_at) FROM inventory.movements WHERE stock_id=r.id AND kind='opening') AS opened
  FROM root r
 ), basis AS (
  SELECT b.*, greatest(0,least(28,coalesce(floor(extract(epoch FROM
   (statement_timestamp()-greatest(b.opened,b.unit_since)))/86400)::integer,0))) AS days FROM boundary b
 ), pool AS (
  SELECT s.id,s.available_qty FROM inventory.stock s CROSS JOIN basis r
  LEFT JOIN merchants.store_branches b ON b.store_id=s.branch_store_id AND b.id=s.branch_id
  WHERE (s.id=r.id OR (s.parent_stock_id=r.id AND b.enabled)) AND s.unit=r.unit
 ), progress AS (
  SELECT p.unit,p.stock_unit_epoch,
   p.quantity::numeric-coalesce((SELECT sum(t.quantity::numeric) FROM inventory.purchase_order_receipts l
    JOIN inventory.stock_receipts t ON t.request_id=l.receipt_id WHERE l.order_id=p.id),0)
   -coalesce((SELECT c.quantity FROM inventory.purchase_order_cancellations c WHERE c.order_id=p.id),0) AS remaining
  FROM inventory.purchase_orders p JOIN basis r ON p.stock_id=r.id
  WHERE p.store_id=target_store
 )
 SELECT jsonb_build_object('storeId',target_store,'itemId',target_offer,'stockId',r.id,'unit',r.unit,
  'historyDays',r.days,
  'available',coalesce((SELECT sum(inventory.saleable_lot_qty(id,available_qty)::numeric) FROM pool),0)::text,
  'consumed',coalesce((SELECT sum(m.quantity::numeric) FROM inventory.movements m
   JOIN inventory.stock s ON s.id=m.stock_id
   WHERE (s.id=r.id OR s.parent_stock_id=r.id) AND m.unit=r.unit AND m.kind='consume'
   AND m.origin='native' AND m.id>r.epoch AND m.recorded_at>statement_timestamp()-make_interval(days=>r.days)
   AND m.recorded_at<=statement_timestamp()),0)::text,
  'incoming',coalesce((SELECT sum(remaining) FROM progress WHERE remaining>0 AND unit=r.unit
    AND stock_unit_epoch=r.epoch),0)::text,
  'unverifiedOrders',(SELECT count(*)::text FROM progress WHERE remaining>0 AND
    (unit<>r.unit OR stock_unit_epoch<>r.epoch)))
 INTO result FROM basis r;
 RETURN coalesce(result,'404'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.replenishment_evidence(uuid,bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.replenishment_evidence(uuid,bigint,bigint) TO scope_runtime;
