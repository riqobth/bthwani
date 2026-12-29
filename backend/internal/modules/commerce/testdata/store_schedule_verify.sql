-- Run against the isolated Store suspension fixture.
BEGIN;
DO $$
DECLARE
 customer uuid:='00000000-0000-4000-8000-000000929001';
 open_hours jsonb:='[[{"opensAt":"00:00","closesAt":"24:00"}],[{"opensAt":"00:00","closesAt":"24:00"}],[{"opensAt":"00:00","closesAt":"24:00"}],[{"opensAt":"00:00","closesAt":"24:00"}],[{"opensAt":"00:00","closesAt":"24:00"}],[{"opensAt":"00:00","closesAt":"24:00"}],[{"opensAt":"00:00","closesAt":"24:00"}]]';
 closed jsonb:='[[],[],[],[],[],[],[]]';
 request uuid:=gen_random_uuid(); result bigint;
BEGIN
 UPDATE merchants.store_availability SET accepting_orders=true,schedule_enabled=true,weekly_hours=closed,
  platform_city_id=NULL WHERE store_id=929002;
 UPDATE catalog.store_items SET ordering_hours=open_hours WHERE id=929002;
 IF catalog.offer_orderable(929002) OR commerce.create_order_with_tender(customer,929002,request,ARRAY[929002::bigint],ARRAY[1],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false)<>-6 THEN
  RAISE EXCEPTION 'Closed Store accepted an open Offer'; END IF;
 UPDATE merchants.store_availability SET weekly_hours=open_hours WHERE store_id=929002;
 UPDATE catalog.store_items SET ordering_hours=closed WHERE id=929002;
 IF catalog.offer_orderable(929002) OR commerce.create_order_with_tender(customer,929002,request,ARRAY[929002::bigint],ARRAY[1],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false)<>-6 THEN
  RAISE EXCEPTION 'Closed Offer accepted an open Store'; END IF;
 UPDATE catalog.store_items SET ordering_hours=open_hours WHERE id=929002;
 IF NOT catalog.offer_orderable(929002) THEN RAISE EXCEPTION 'Open Store and Offer not orderable'; END IF;
 IF commerce.create_order_with_tender(customer,929002,gen_random_uuid(),ARRAY[929002::bigint],ARRAY[1],
  'delivery',929999,'Address','Recipient','store',NULL,NULL,NULL,'wallet',false)<>-6 THEN
  RAISE EXCEPTION 'Uncovered delivery accepted'; END IF;
 result:=commerce.create_order_with_tender(customer,929002,request,ARRAY[929002::bigint],ARRAY[1],
  'delivery',929002,'Address','Recipient','store',NULL,NULL,NULL,'wallet',false);
 IF result<=0 THEN RAISE EXCEPTION 'Covered delivery failed: %',result; END IF;
 UPDATE merchants.store_availability SET weekly_hours=closed WHERE store_id=929002;
 IF commerce.create_order_with_tender(customer,929002,request,ARRAY[929002::bigint],ARRAY[1],
  'delivery',929002,'Address','Recipient','store',NULL,NULL,NULL,'wallet',false)<>result THEN
  RAISE EXCEPTION 'Committed order replay failed after closing'; END IF;
 UPDATE merchants.store_availability SET weekly_hours=open_hours,platform_city_id=929002,
  outside_platform_hours_policy='delivery_only' WHERE store_id=929002;
 IF geography.set_city_operating_hours('00000000-0000-4000-8000-000000929003',929002,true,closed,1)<>2 THEN
  RAISE EXCEPTION 'Platform hours setup failed'; END IF;
 result:=commerce.create_order_with_tender(customer,929002,gen_random_uuid(),ARRAY[929002::bigint],ARRAY[1],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false);
 IF result<=0 THEN RAISE EXCEPTION 'Platform delivery closure blocked permitted pickup: %',result; END IF;
 BEGIN
  PERFORM commerce.create_order_with_tender(customer,929002,gen_random_uuid(),ARRAY[929002::bigint],ARRAY[1],
   'delivery',929002,'Address','Recipient','store',NULL,NULL,NULL,'wallet',false);
  RAISE EXCEPTION 'Platform closure accepted delivery';
 EXCEPTION WHEN serialization_failure THEN NULL;
 END;
 UPDATE merchants.store_availability SET outside_platform_hours_policy='all_orders' WHERE store_id=929002;
 BEGIN
  PERFORM commerce.create_order_with_tender(customer,929002,gen_random_uuid(),ARRAY[929002::bigint],ARRAY[1],
   'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false);
  RAISE EXCEPTION 'Platform closure accepted pickup under all-orders policy';
 EXCEPTION WHEN serialization_failure THEN NULL;
 END;
END;
$$;
ROLLBACK;
