-- Disposable public discount checkout integration fixture.
BEGIN;
-- Synthetic fixture in the disposable verification database.
SET session_replication_role=replica;
INSERT INTO identity.people(id) VALUES (926001),(926002),(926003);
INSERT INTO identity.identity_links(provider_subject,person_id)
VALUES ('00000000-0000-4000-8000-000000926001',926001),
 ('00000000-0000-4000-8000-000000926003',926003);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (926002,926002,'active');
INSERT INTO merchants.stores(id,name) VALUES (926002,'Synthetic expiry store');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES (926002,926002);
INSERT INTO merchants.store_drafts(store_id,request_id,original_name,city,address,stage,published_at)
VALUES (926002,'00000000-0000-4000-8000-000000926002','Synthetic expiry store','City','Address','published',now());
INSERT INTO merchants.store_availability(store_id,pickup_enabled,delivery_enabled) VALUES (926002,true,false);
INSERT INTO geography.cities(id,country_code,name,created_by) OVERRIDING SYSTEM VALUE VALUES (926002,'YE','Synthetic threshold checkout city',926002);
INSERT INTO geography.service_areas(id,city_id,name,created_by) OVERRIDING SYSTEM VALUE VALUES (926002,926002,'Synthetic threshold checkout area',926002);
INSERT INTO merchants.store_service_areas(store_id,service_area_id) VALUES (926002,926002);
INSERT INTO promotions.coupons(id,store_id,code,title,discount_type,discount_value,currency) OVERRIDING SYSTEM VALUE
VALUES (926002,926002,'FREE','Synthetic discount','fixed_minor',100,'USD');
INSERT INTO catalog.products(id,title,scope_store_id) OVERRIDING SYSTEM VALUE
VALUES (926003,'Synthetic item',926002);
INSERT INTO catalog.variants(id,product_id,label,gtin) OVERRIDING SYSTEM VALUE
VALUES (926004,926003,'Unit',NULL);
INSERT INTO catalog.store_skus(id,variant_id,store_id)
VALUES ('00000000-0000-4000-8000-000000926005',926004,926002);
INSERT INTO inventory.stock(id,sku_id,unit,available_qty)
VALUES ('00000000-0000-4000-8000-000000926006','00000000-0000-4000-8000-000000926005','unit',10);
INSERT INTO catalog.store_items(id,store_id,request_id,unit,price_minor,currency,sku_id,stock_id)
VALUES (926002,926002,'00000000-0000-4000-8000-000000926007','unit',100,'USD',
 '00000000-0000-4000-8000-000000926005','00000000-0000-4000-8000-000000926006');
INSERT INTO inventory.stock_lots(id,root_stock_id,code,expires_on,unit)
VALUES ('00000000-0000-4000-8000-000000926008','00000000-0000-4000-8000-000000926006','expired',
 timezone('Asia/Aden',clock_timestamp())::date-1,'unit'),
 ('00000000-0000-4000-8000-000000926009','00000000-0000-4000-8000-000000926006','valid',
 timezone('Asia/Aden',clock_timestamp())::date+1,'unit');
INSERT INTO inventory.stock_lot_balances(stock_id,lot_id,quantity)
VALUES ('00000000-0000-4000-8000-000000926006','00000000-0000-4000-8000-000000926008',7),
 ('00000000-0000-4000-8000-000000926006','00000000-0000-4000-8000-000000926009',3);
INSERT INTO identity.identity_links(provider_subject,person_id)
VALUES ('00000000-0000-4000-8000-000000926002',926002);
INSERT INTO operators.operators(id,person_id,state) VALUES (926003,926003,'active');
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (926002,926002);
UPDATE merchants.store_availability SET delivery_enabled=true WHERE store_id=926002;
UPDATE inventory.stock SET available_qty=100 WHERE id='00000000-0000-4000-8000-000000926006';
UPDATE inventory.stock_lot_balances SET quantity=CASE WHEN lot_id='00000000-0000-4000-8000-000000926009' THEN 100 ELSE 0 END
 WHERE stock_id='00000000-0000-4000-8000-000000926006';
SET session_replication_role=origin;

SET session_replication_role=replica;
INSERT INTO promotions.coupons(id,store_id,code,title,discount_type,discount_value,currency) OVERRIDING SYSTEM VALUE VALUES
 (926011,926002,'AUTO60','Best public','fixed_minor',60,'USD'),
 (926012,926002,'AUTO40','Other public','fixed_minor',40,'USD'),
 (926013,926002,'TIE60','Tie public','fixed_minor',60,'USD');
INSERT INTO promotions.campaigns(id,store_id,coupon_id,title,starts_at,ends_at,budget_cap_minor,budget_currency,platform_opt_in,featured)
 OVERRIDING SYSTEM VALUE VALUES
 (926011,926002,926011,'Best public',now()-interval '1 hour',now()+interval '1 day',100,'USD',false,false),
 (926012,926002,926012,'Other public',now()-interval '1 hour',now()+interval '1 day',NULL,NULL,true,true),
 (926013,926002,926013,'Tie public',now()-interval '1 hour',now()+interval '1 day',NULL,NULL,false,false);
SET session_replication_role=origin;
DO $test$
DECLARE customer uuid:='00000000-0000-4000-8000-000000926001';
 req uuid; q jsonb; body jsonb; result bigint; accepted bigint; rejected boolean; stock_before bigint; enabled_campaigns bigint[];
BEGIN
 q:=promotions.public_discount_quote(926002,200,'USD');
 IF q#>>'{discount,campaignId}' IS DISTINCT FROM '926011' OR q->>'finalSubtotalMinor' IS DISTINCT FROM '140' THEN
  RAISE EXCEPTION 'Ranking or stable tie failed: %',q; END IF;
 IF promotions.public_discount_quote(926002,200,'YER')#>>'{discount,campaignId}' IS NOT NULL THEN
  RAISE EXCEPTION 'Currency mismatch was allowed'; END IF;
 IF promotions.validate_store_coupon(926002,'AUTO40',200,'USD')->>'reason' IS DISTINCT FROM 'public_automatic'
  OR promotions.validate_store_coupon(926002,'FREE',200,'USD')->>'valid' IS DISTINCT FROM 'true' THEN
  RAISE EXCEPTION 'Explicit code policy failed'; END IF;
 req:='00000000-0000-4000-8000-000000926061';
 body:=jsonb_build_object('requestId',req,'storeId',926002,'automaticDiscountReview',
  jsonb_build_object('campaignId',926011,'code','AUTO60','discountMinor',60));
 IF commerce.guard_checkout_attempt(customer,req,body) IS DISTINCT FROM 1 THEN
  RAISE EXCEPTION 'Direct automatic review was rejected'; END IF;
 IF NOT EXISTS(SELECT FROM commerce.checkout_attempts WHERE request_id=req AND reviewed_body=body)
 THEN RAISE EXCEPTION 'Direct automatic review was not saved'; END IF;
 result:=commerce.create_order_with_tender(customer,926002,req,ARRAY[926002::bigint],ARRAY[2],
  'delivery',926002,'Address','Recipient','store',NULL,NULL,'AUTO60','wallet',false);
 IF result<=0 OR NOT EXISTS(SELECT FROM commerce.orders WHERE id=result AND total_minor=140)
  OR NOT EXISTS(SELECT FROM promotions.order_redemptions WHERE order_id=result AND campaign_id=926011 AND discount_minor=60)
  OR (SELECT spent_minor FROM promotions.campaigns WHERE id=926011)<>60 THEN
  RAISE EXCEPTION 'Automatic checkout failed: %',result; END IF;
 accepted:=result;
 PERFORM commerce.close_checkout_attempt(customer,req);
 -- Remaining budget excludes the former winner. A newly better choice needs review.
 q:=promotions.public_discount_quote(926002,200,'USD');
 IF q#>>'{discount,campaignId}' IS DISTINCT FROM '926013' THEN RAISE EXCEPTION 'Budget ranking failed: %',q; END IF;
 req:='00000000-0000-4000-8000-000000926062';
 body:=jsonb_build_object('requestId',req,'storeId',926002,'automaticDiscountReview',
  jsonb_build_object('campaignId',926011,'code','AUTO60','discountMinor',60));
 PERFORM commerce.save_checkout_attempt(customer,req,body);
 rejected:=false;
 BEGIN
  PERFORM commerce.create_order_with_tender(customer,926002,req,ARRAY[926002::bigint],ARRAY[2],
   'delivery',926002,'Address','Recipient','store',NULL,NULL,'AUTO60','wallet',false);
 EXCEPTION WHEN serialization_failure THEN rejected:=true; END;
 IF NOT rejected OR EXISTS(SELECT FROM commerce.orders WHERE request_id=req)
  OR (SELECT spent_minor FROM promotions.campaigns WHERE id=926011)<>60 THEN
  RAISE EXCEPTION 'Changed discount did not roll back'; END IF;
 PERFORM commerce.close_checkout_attempt(customer,req);
 req:='00000000-0000-4000-8000-000000926061';
 UPDATE promotions.campaigns SET enabled=false WHERE store_id=926002;
 result:=commerce.create_order_with_tender(customer,926002,req,ARRAY[926002::bigint],ARRAY[2],
  'delivery',926002,'Address','Recipient','store',NULL,NULL,'AUTO60','wallet',false);
 IF result<>accepted THEN RAISE EXCEPTION 'Replay changed accepted order: %',result; END IF;
 q:=promotions.public_discount_quote(926002,200,'USD');
 IF q->'discount' IS DISTINCT FROM 'null'::jsonb OR q->>'finalSubtotalMinor'<>'200' THEN
  RAISE EXCEPTION 'No-discount quote failed: %',q; END IF;
 req:='00000000-0000-4000-8000-000000926063';
 body:=jsonb_build_object('requestId',req,'storeId',926002,'automaticDiscountReview',jsonb_build_object('discountMinor',0));
 PERFORM commerce.save_checkout_attempt(customer,req,body);
 UPDATE promotions.campaigns SET enabled=true WHERE id=926012;
 rejected:=false;
 BEGIN
  PERFORM commerce.create_order_with_tender(customer,926002,req,ARRAY[926002::bigint],ARRAY[1],
   'delivery',926002,'Address','Recipient','store',NULL,NULL,NULL,'wallet',false);
 EXCEPTION WHEN serialization_failure THEN rejected:=true; END;
 IF NOT rejected OR EXISTS(SELECT FROM commerce.orders WHERE request_id=req) THEN
  RAISE EXCEPTION 'Newly eligible discount was silently skipped'; END IF;
 PERFORM commerce.close_checkout_attempt(customer,req);
 req:='00000000-0000-4000-8000-000000926064';
 body:=jsonb_build_object('requestId',req,'storeId',926002,'couponCode','FREE');
 PERFORM commerce.save_checkout_attempt(customer,req,body);
 result:=commerce.create_order_with_tender(customer,926002,req,ARRAY[926002::bigint],ARRAY[2],
  'delivery',926002,'Address','Recipient','store',NULL,NULL,'FREE','wallet',false);
 IF result<=0 OR NOT EXISTS(SELECT FROM promotions.order_redemptions WHERE order_id=result AND campaign_id IS NULL AND code='FREE') THEN
  RAISE EXCEPTION 'Private code failed: %',result; END IF;
 PERFORM commerce.close_checkout_attempt(customer,req);
 -- An altered amount cannot reduce the payable total.
 req:='00000000-0000-4000-8000-000000926068';
 body:=jsonb_build_object('requestId',req,'storeId',926002,'automaticDiscountReview',
  jsonb_build_object('campaignId',926012,'code','AUTO40','discountMinor',199));
 IF commerce.save_checkout_attempt(customer,req,body) IS DISTINCT FROM 1 THEN
  RAISE EXCEPTION 'Tampered review setup failed'; END IF;
 rejected:=false;
 BEGIN
  PERFORM commerce.create_order_with_tender(customer,926002,req,ARRAY[926002::bigint],ARRAY[2],
   'delivery',926002,'Address','Recipient','store',NULL,NULL,'AUTO40','wallet',false);
 EXCEPTION WHEN serialization_failure THEN rejected:=true; END;
 IF NOT rejected OR EXISTS(SELECT FROM commerce.orders WHERE request_id=req) THEN
  RAISE EXCEPTION 'Tampered discount was accepted'; END IF;
 PERFORM commerce.close_checkout_attempt(customer,req);
 -- A zero fee in another currency must never be recorded against the order.
 SELECT array_agg(id) INTO enabled_campaigns FROM promotions.campaigns WHERE store_id=926002 AND enabled;
 UPDATE promotions.campaigns SET enabled=false WHERE store_id=926002;
 INSERT INTO geography.service_area_geofences(service_area_id,geometry_kind,center_lat,center_lng,radius_meters,
  base_fee_minor,currency,updated_by) VALUES(926002,'circle',15,44,1000,0,'EUR',926002);
 req:='00000000-0000-4000-8000-000000926069';
 body:=jsonb_build_object('requestId',req,'storeId',926002,'automaticDiscountReview',jsonb_build_object('discountMinor',0));
 IF commerce.save_checkout_attempt(customer,req,body)<>1 THEN RAISE EXCEPTION 'Currency review setup failed'; END IF;
 SELECT available_qty INTO stock_before FROM inventory.stock WHERE id='00000000-0000-4000-8000-000000926006';
 result:=commerce.create_order_with_tender(customer,926002,req,ARRAY[926002::bigint],ARRAY[1],
  'delivery',926002,'Address','Recipient','store',NULL,NULL,NULL,'wallet',false);
 IF result<>-6 OR EXISTS(SELECT FROM commerce.orders WHERE request_id=req)
  OR (SELECT available_qty FROM inventory.stock WHERE id='00000000-0000-4000-8000-000000926006')<>stock_before
 THEN RAISE EXCEPTION 'Mismatched fee currency did not roll back: %',result; END IF;
 UPDATE geography.service_area_geofences SET currency='USD' WHERE service_area_id=926002;
 result:=commerce.create_order_with_tender(customer,926002,req,ARRAY[926002::bigint],ARRAY[1],
  'delivery',926002,'Address','Recipient','store',NULL,NULL,NULL,'wallet',false);
 IF result<=0 OR NOT EXISTS(SELECT FROM commerce.order_delivery_base_fees WHERE order_id=result AND currency='USD')
 THEN RAISE EXCEPTION 'Matching fee currency failed: %',result; END IF;
 PERFORM commerce.close_checkout_attempt(customer,req);
 UPDATE promotions.campaigns SET enabled=id=ANY(enabled_campaigns) WHERE store_id=926002;
 -- The delivery minimum uses the discounted goods subtotal.
 q:=merchants.publish_delivery_threshold_policy('00000000-0000-4000-8000-000000926003',
  '00000000-0000-4000-8000-000000926066',(merchants.public_delivery_thresholds(926002)->>'platformVersion')::bigint,true,true);
 q:=merchants.save_store_delivery_thresholds('00000000-0000-4000-8000-000000926002',926002,
  '00000000-0000-4000-8000-000000926067',0,(q->>'version')::bigint,'USD',180,250);
 IF jsonb_typeof(q) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Threshold setup failed: %',q; END IF;
 req:='00000000-0000-4000-8000-000000926065';
 body:=jsonb_build_object('requestId',req,'storeId',926002,'automaticDiscountReview',
  jsonb_build_object('campaignId',926012,'code','AUTO40','discountMinor',40),
  'deliveryThresholdReview',jsonb_build_object('version',q->'version','platformVersion',q->'platformVersion'));
 IF commerce.save_checkout_attempt(customer,req,body)<>1 THEN RAISE EXCEPTION 'Threshold review failed'; END IF;
 result:=commerce.create_order_with_tender(customer,926002,req,ARRAY[926002::bigint],ARRAY[2],
  'delivery',926002,'Address','Recipient','store',NULL,NULL,'AUTO40','wallet',false);
 IF result<>-6 OR EXISTS(SELECT FROM commerce.orders WHERE request_id=req)
  OR (SELECT redeemed_count FROM promotions.coupons WHERE id=926012)<>0
 THEN RAISE EXCEPTION 'Discounted threshold did not roll back: %',result; END IF;
END $test$;
ROLLBACK;
