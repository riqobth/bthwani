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
 op uuid:='00000000-0000-4000-8000-000000926003';
 req uuid:='00000000-0000-4000-8000-000000926051';
 result bigint; fee jsonb;
BEGIN
 fee:=geography.public_delivery_base_fee(926002);
 IF fee->'baseFeeMinor' IS DISTINCT FROM 'null'::jsonb OR fee->'revision' IS DISTINCT FROM 'null'::jsonb
 THEN RAISE EXCEPTION 'Unconfigured fee read failed: %',fee; END IF;
 result:=commerce.create_order_with_tender(customer,926002,'00000000-0000-4000-8000-000000926050',
  ARRAY[926002::bigint],ARRAY[1],'delivery',926002,'Address','Recipient','store',NULL,NULL,NULL,'wallet',false);
 IF result<=0 OR NOT EXISTS(SELECT FROM commerce.order_delivery_base_fees
  WHERE order_id=result AND base_fee_minor IS NULL AND revision IS NULL)
 THEN RAISE EXCEPTION 'Unconfigured fee evidence missing: %',result; END IF;
 fee:=geography.set_service_area_geofence(op,926002,'circle',15.3,44.2,5000,NULL,50,'USD',NULL);
 IF fee->>'revision' IS DISTINCT FROM '1' OR geography.public_delivery_base_fee(926002)->>'baseFeeMinor'<>'50'
 THEN RAISE EXCEPTION 'Configured fee read failed: %',fee; END IF;
 result:=commerce.create_order_with_tender(customer,926002,req,ARRAY[926002::bigint],ARRAY[1],
  'delivery',926002,'Address','Recipient','store',NULL,NULL,NULL,'wallet',false);
 IF result<>-6 OR EXISTS(SELECT FROM commerce.orders WHERE request_id=req)
 THEN RAISE EXCEPTION 'Unfunded fee created an order: %',result; END IF;
 -- A previously committed order keeps its original terms.
 IF commerce.create_order_with_tender(customer,926002,'00000000-0000-4000-8000-000000926050',
  ARRAY[926002::bigint],ARRAY[1],'delivery',926002,'Address','Recipient','store',NULL,NULL,NULL,'wallet',false)<=0
 THEN RAISE EXCEPTION 'Committed fee replay failed'; END IF;
 fee:=geography.set_service_area_geofence(op,926002,'circle',15.3,44.2,5000,NULL,0,'USD',1);
 IF fee->>'revision' IS DISTINCT FROM '2' THEN RAISE EXCEPTION 'Zero fee publication failed'; END IF;
 result:=commerce.create_order_with_tender(customer,926002,req,ARRAY[926002::bigint],ARRAY[1],
  'delivery',926002,'Address','Recipient','store',NULL,NULL,NULL,'wallet',false);
 IF result<=0 OR NOT EXISTS(SELECT FROM commerce.order_delivery_base_fees
  WHERE order_id=result AND base_fee_minor=0 AND currency='USD' AND revision='2')
 THEN RAISE EXCEPTION 'Zero fee checkout evidence failed: %',result; END IF;
 BEGIN
  UPDATE commerce.order_delivery_base_fees SET revision='3' WHERE order_id=result;
  RAISE EXCEPTION 'Fee evidence was mutable';
 EXCEPTION WHEN SQLSTATE '55000' THEN NULL; END;
END $test$;
ROLLBACK;
