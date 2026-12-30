-- Uses the synthetic checkout fixture in the disposable verification database.
BEGIN;
UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date+2
 WHERE root_stock_id='00000000-0000-4000-8000-000000902006';
DO $$
DECLARE customer uuid:='00000000-0000-4000-8000-000000902001';
 new_order bigint; original text; current_version text;
BEGIN
 current_version:=catalog.public_catalogue_lookup(902002,ARRAY[902002::bigint])#>>'{0,catalogIdentityVersion}';
 IF current_version IS NULL OR current_version !~ '^[a-f0-9]{64}$' THEN
  RAISE EXCEPTION 'Current offer lacks catalogue identity'; END IF;
 new_order:=commerce.create_order_with_tender(customer,902002,gen_random_uuid(),ARRAY[902002::bigint],
  ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false);
 IF new_order<=0 THEN RAISE EXCEPTION 'Checkout failed: %',new_order; END IF;
 SELECT i.catalog_identity_version INTO original FROM commerce.customer_order_items i
  WHERE i.provider_subject=customer AND i.order_id=new_order AND i.item_id=902002;
 IF original IS DISTINCT FROM current_version THEN RAISE EXCEPTION 'Order identity was not captured'; END IF;
 UPDATE catalog.products SET revision=revision+1 WHERE id=902003;
 current_version:=catalog.public_catalogue_lookup(902002,ARRAY[902002::bigint])#>>'{0,catalogIdentityVersion}';
 IF current_version IS NULL OR current_version=original OR NOT EXISTS(
  SELECT FROM commerce.order_items i WHERE i.order_id=new_order AND i.item_id=902002 AND i.catalog_identity_version=original)
 THEN RAISE EXCEPTION 'Historical identity changed with current catalogue'; END IF;
 BEGIN
  UPDATE commerce.order_items i SET catalog_identity_version=current_version WHERE i.order_id=new_order AND i.item_id=902002;
  RAISE EXCEPTION 'Order identity was mutable';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
END $$;
ROLLBACK;
