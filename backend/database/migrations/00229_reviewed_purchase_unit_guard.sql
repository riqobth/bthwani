-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION inventory.create_reviewed_purchase(subject uuid,target_store bigint,target_offer bigint,
 request_key uuid,supplier uuid,supplier_name text,units integer,expected_stock uuid,expected_epoch bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; prior inventory.purchase_orders%ROWTYPE; stock uuid; epoch bigint;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF expected_stock IS NULL OR expected_epoch IS NULL OR expected_epoch<0 OR supplier IS NULL OR
  request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
 THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.purchase:'||request_key::text,0));
 SELECT * INTO prior FROM inventory.purchase_orders WHERE request_id=request_key;
 IF FOUND THEN
  IF (prior.actor_id,prior.store_id,prior.offer_id,prior.stock_id,prior.stock_unit_epoch)
   IS DISTINCT FROM (actor,target_store,target_offer,expected_stock,expected_epoch) THEN RETURN '409'::jsonb; END IF;
 ELSE
  SELECT s.id INTO stock FROM catalog.store_items i JOIN inventory.stock s ON s.id=i.stock_id
   WHERE i.store_id=target_store AND i.id=target_offer AND s.parent_stock_id IS NULL FOR SHARE OF s;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT coalesce(max(id),0) INTO epoch FROM inventory.movements WHERE stock_id=stock AND kind='unit_recount';
  IF (stock,epoch) IS DISTINCT FROM (expected_stock,expected_epoch) THEN RETURN '409'::jsonb; END IF;
 END IF;
 RETURN inventory.create_supplier_purchase(subject,target_store,target_offer,request_key,supplier,supplier_name,units);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.create_reviewed_purchase(uuid,bigint,bigint,uuid,uuid,text,integer,uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.create_reviewed_purchase(uuid,bigint,bigint,uuid,uuid,text,integer,uuid,bigint) TO scope_runtime;
