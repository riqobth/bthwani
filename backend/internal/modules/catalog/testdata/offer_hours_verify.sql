BEGIN;
INSERT INTO identity.identity_links(provider_subject,person_id)
 VALUES('00000000-0000-4000-8000-000000902002',902002);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(902002,902002);
DO $$
DECLARE
 owner_id uuid:='00000000-0000-4000-8000-000000902002';
 customer uuid:='00000000-0000-4000-8000-000000902001';
 outsider uuid:='00000000-0000-4000-8000-000000902003';
 closed jsonb:='[[],[],[],[],[],[],[]]';
 opened jsonb;
 rev bigint; next bigint; order_id bigint; replay bigint; request uuid:=gen_random_uuid();
BEGIN
 SELECT jsonb_agg('[{"opensAt":"00:00","closesAt":"24:00"}]'::jsonb ORDER BY n)
 INTO opened FROM generate_series(1,7) n;
 SELECT revision INTO STRICT rev FROM catalog.store_items WHERE id=902002;
 IF catalog.set_offer_hours(outsider,902002,902002,rev,closed)<>0 OR
  catalog.set_offer_hours(owner_id,902002,902002,rev,'[[]]')<>-2 THEN
  RAISE EXCEPTION 'Offer hours authorization or validation failed'; END IF;
 SELECT revision INTO STRICT rev FROM catalog.store_items WHERE id=902002;
 next:=catalog.set_offer_hours(owner_id,902002,902002,rev,closed);
 IF next<>rev+1 OR catalog.set_offer_hours(owner_id,902002,902002,rev,closed)<>next OR
  catalog.set_offer_hours(owner_id,902002,902002,rev,opened)<>-1 THEN
  RAISE EXCEPTION 'Offer hours revision or replay failed'; END IF;
 IF catalog.offer_orderable(902002) OR
  (SELECT offer->'orderingHours' FROM catalog.public_store_items WHERE id=902002) IS DISTINCT FROM closed OR
  (SELECT offer->>'orderingHoursOpen' FROM catalog.public_store_items WHERE id=902002) IS DISTINCT FROM 'false' THEN
  RAISE EXCEPTION 'Closed Offer projection or eligibility failed'; END IF;
 IF commerce.create_order_with_tender(customer,902002,request,ARRAY[902002::bigint],ARRAY[1],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false)<>-6 OR
  EXISTS(SELECT FROM commerce.orders WHERE request_id=request) THEN
  RAISE EXCEPTION 'Closed Offer accepted checkout'; END IF;
 rev:=catalog.set_offer_hours(owner_id,902002,902002,next,opened);
 IF rev<>next+1 OR (SELECT offer->>'orderingHoursOpen' FROM catalog.public_store_items WHERE id=902002) IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Offer hours update failed'; END IF;
 order_id:=commerce.create_order_with_tender(customer,902002,request,ARRAY[902002::bigint],ARRAY[1],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false);
 IF order_id<=0 THEN RAISE EXCEPTION 'Open Offer checkout failed: %',order_id; END IF;
 SELECT revision INTO STRICT rev FROM catalog.store_items WHERE id=902002;
 next:=catalog.set_offer_hours(owner_id,902002,902002,rev,closed);
 replay:=commerce.create_order_with_tender(customer,902002,request,ARRAY[902002::bigint],ARRAY[1],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false);
 IF next<>rev+1 OR replay IS DISTINCT FROM order_id THEN
  RAISE EXCEPTION 'Committed order replay failed after closure: rev %, next %, order %, replay %',rev,next,order_id,replay; END IF;
 IF catalog.set_offer_hours(owner_id,902002,902002,next,NULL)<>next+1 THEN
  RAISE EXCEPTION 'Offer hours removal failed'; END IF;
 IF NOT merchants.schedule_open_at(true,'[[{"opensAt":"22:00","closesAt":"02:00"}],[],[],[],[],[],[]]',
  ARRAY[]::date[],'2026-12-28 01:00:00+03') OR
  merchants.schedule_open_at(true,'[[{"opensAt":"22:00","closesAt":"02:00"}],[],[],[],[],[],[]]',
  ARRAY[]::date[],'2026-12-28 02:00:00+03') THEN
  RAISE EXCEPTION 'Overnight boundary failed'; END IF;
END $$;
SET LOCAL ROLE scope_runtime;
DO $$
BEGIN
 IF NOT EXISTS(SELECT FROM catalog.owner_offer_hours WHERE
  provider_subject='00000000-0000-4000-8000-000000902002' AND store_id=902002 AND id=902002) THEN
  RAISE EXCEPTION 'Runtime Offer hours readback failed'; END IF;
END $$;
RESET ROLE;
ROLLBACK;
