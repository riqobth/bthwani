-- Disposable checkout threshold integration fixture.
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

DO $test$
DECLARE customer uuid:='00000000-0000-4000-8000-000000926001';
 merchant uuid:='00000000-0000-4000-8000-000000926002';
 op uuid:='00000000-0000-4000-8000-000000926003';
 req uuid; p jsonb; review jsonb; body jsonb; result bigint; accepted bigint; n integer;
BEGIN
 p:=merchants.publish_delivery_threshold_policy(op,'00000000-0000-4000-8000-000000926021',
  (merchants.public_delivery_thresholds(926002)->>'platformVersion')::bigint,true,true);
 IF jsonb_typeof(p)<>'object' THEN RAISE EXCEPTION 'Platform policy failed: %',p; END IF;
 p:=merchants.save_store_delivery_thresholds(merchant,926002,'00000000-0000-4000-8000-000000926022',
  0,(p->>'version')::bigint,'USD',200,400);
 IF jsonb_typeof(p)<>'object' THEN RAISE EXCEPTION 'Store policy failed: %',p; END IF;
 review:=jsonb_build_object('version',p->'version','platformVersion',p->'platformVersion');
 IF merchants.public_delivery_thresholds(926002)->>'minimumMinor'<>'200' THEN
  RAISE EXCEPTION 'Public minimum missing'; END IF;
 -- 1 is below minimum, 2 meets minimum, 4 meets free threshold.
 FOR n IN 1..4 LOOP
  req:=('00000000-0000-4000-8000-'||lpad((926030+n)::text,12,'0'))::uuid;
  body:=jsonb_build_object('requestId',req,'storeId',926002,'deliveryThresholdReview',review);
  IF commerce.save_checkout_attempt(customer,req,body)<>1 THEN RAISE EXCEPTION 'Save failed'; END IF;
  result:=commerce.create_order_with_tender(customer,926002,req,ARRAY[926002::bigint],ARRAY[n],
   'delivery',926002,'Address','Recipient','store',NULL,NULL,NULL,'wallet',false);
  IF n=1 THEN
   IF result<>-6 OR EXISTS(SELECT FROM commerce.orders WHERE request_id=req)
    OR (SELECT available_qty FROM inventory.stock WHERE id='00000000-0000-4000-8000-000000926006')<>100
   THEN RAISE EXCEPTION 'Below minimum did not roll back: %',result; END IF;
  ELSE
   IF result<=0 OR NOT EXISTS(SELECT FROM commerce.order_delivery_threshold_evidence
    WHERE order_id=result AND qualifying_minor=n*100 AND minimum_minor=200 AND free_threshold_minor=400
     AND free_threshold_met=(n>=4)) THEN RAISE EXCEPTION 'Threshold evidence failed for %: %',n,result; END IF;
   IF n=4 THEN accepted:=result; END IF;
  END IF;
  PERFORM commerce.close_checkout_attempt(customer,req);
 END LOOP;
 -- Coupon is applied before checking the minimum and is rolled back on rejection.
 req:='00000000-0000-4000-8000-000000926040';
 body:=jsonb_build_object('requestId',req,'storeId',926002,'couponCode','FREE','deliveryThresholdReview',review);
 PERFORM commerce.save_checkout_attempt(customer,req,body);
 result:=commerce.create_order_with_tender(customer,926002,req,ARRAY[926002::bigint],ARRAY[2],
  'delivery',926002,'Address','Recipient','store',NULL,NULL,'FREE','wallet',false);
 IF result<>-6 OR EXISTS(SELECT FROM commerce.orders WHERE request_id=req)
  OR (SELECT redeemed_count FROM promotions.coupons WHERE id=926002)<>0 THEN
  RAISE EXCEPTION 'Discounted minimum did not roll back: %',result; END IF;
 PERFORM commerce.close_checkout_attempt(customer,req);
 -- A coupon can move a basket below the free threshold. Equality qualifies.
 FOR n IN 4..5 LOOP
  req:=('00000000-0000-4000-8000-'||lpad((926040+n)::text,12,'0'))::uuid;
  body:=jsonb_build_object('requestId',req,'storeId',926002,'couponCode','FREE','deliveryThresholdReview',review);
  PERFORM commerce.save_checkout_attempt(customer,req,body);
  result:=commerce.create_order_with_tender(customer,926002,req,ARRAY[926002::bigint],ARRAY[n],
   'delivery',926002,'Address','Recipient','store',NULL,NULL,'FREE','wallet',false);
  IF result<=0 OR NOT EXISTS(SELECT FROM commerce.order_delivery_threshold_evidence
   WHERE order_id=result AND qualifying_minor=n*100-100 AND free_threshold_minor=400
    AND free_threshold_met=(n=5))
  THEN RAISE EXCEPTION 'Discounted free threshold failed for %: %',n,result; END IF;
  IF commerce.create_order_with_tender(customer,926002,req,ARRAY[926002::bigint],ARRAY[n],
   'delivery',926002,'Address','Recipient','store',NULL,NULL,'FREE','wallet',false) IS DISTINCT FROM result
  THEN RAISE EXCEPTION 'Discounted threshold replay failed for %',n; END IF;
  PERFORM commerce.close_checkout_attempt(customer,req);
 END LOOP;
 -- A new platform revision invalidates a review, while a committed order replays.
 p:=merchants.publish_delivery_threshold_policy(op,'00000000-0000-4000-8000-000000926023',
  (review->>'platformVersion')::bigint,false,true);
 req:='00000000-0000-4000-8000-000000926041';
 body:=jsonb_build_object('requestId',req,'storeId',926002,'deliveryThresholdReview',review);
 PERFORM commerce.save_checkout_attempt(customer,req,body);
 result:=commerce.create_order_with_tender(customer,926002,req,ARRAY[926002::bigint],ARRAY[4],
  'delivery',926002,'Address','Recipient','store',NULL,NULL,NULL,'wallet',false);
 IF result<>-6 OR EXISTS(SELECT FROM commerce.orders WHERE request_id=req)
  OR merchants.public_delivery_thresholds(926002)->>'requiresReview'<>'true'
 THEN RAISE EXCEPTION 'Revocation did not fence checkout: %',result; END IF;
 req:='00000000-0000-4000-8000-000000926034';
 result:=commerce.create_order_with_tender(customer,926002,req,ARRAY[926002::bigint],ARRAY[4],
  'delivery',926002,'Address','Recipient','store',NULL,NULL,NULL,'wallet',false);
 IF result IS DISTINCT FROM accepted OR NOT EXISTS(SELECT FROM commerce.order_delivery_threshold_evidence
  WHERE order_id=accepted AND free_threshold_met AND platform_version=(review->>'platformVersion')::bigint)
 THEN RAISE EXCEPTION 'Replay lost original evidence: %',result; END IF;
 BEGIN
  UPDATE commerce.order_delivery_threshold_evidence SET qualifying_minor=500 WHERE order_id=accepted;
  RAISE EXCEPTION 'Threshold evidence was mutable';
 EXCEPTION WHEN SQLSTATE '55000' THEN NULL; END;
END $test$;
ROLLBACK;
