-- Synthetic fixture in the disposable verification database.
SET session_replication_role=replica;
INSERT INTO identity.people(id) VALUES (902001),(902002),(902003);
INSERT INTO identity.identity_links(provider_subject,person_id)
VALUES ('00000000-0000-4000-8000-000000902001',902001),
 ('00000000-0000-4000-8000-000000902003',902003);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (902002,902002,'active');
INSERT INTO merchants.stores(id,name) VALUES (902002,'Synthetic expiry store');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES (902002,902002);
INSERT INTO merchants.store_drafts(store_id,request_id,original_name,city,address,stage,published_at)
VALUES (902002,'00000000-0000-4000-8000-000000902002','Synthetic expiry store','City','Address','published',now());
INSERT INTO merchants.store_availability(store_id,pickup_enabled,delivery_enabled) VALUES (902002,true,false);
INSERT INTO geography.cities(id,country_code,name,created_by) OVERRIDING SYSTEM VALUE VALUES (902002,'YE','Synthetic city',902002);
INSERT INTO geography.service_areas(id,city_id,name,created_by) OVERRIDING SYSTEM VALUE VALUES (902002,902002,'Synthetic area',902002);
INSERT INTO merchants.store_service_areas(store_id,service_area_id) VALUES (902002,902002);
INSERT INTO promotions.coupons(id,store_id,code,title,discount_type,discount_value,currency) OVERRIDING SYSTEM VALUE
VALUES (902002,902002,'FREE','Synthetic discount','fixed_minor',100,'USD');
INSERT INTO catalog.products(id,store_id,title)
VALUES ('00000000-0000-4000-8000-000000902003',902002,'Synthetic item');
INSERT INTO catalog.variants(id,product_id,store_id)
VALUES ('00000000-0000-4000-8000-000000902004','00000000-0000-4000-8000-000000902003',902002);
INSERT INTO catalog.store_skus(id,variant_id,store_id)
VALUES ('00000000-0000-4000-8000-000000902005','00000000-0000-4000-8000-000000902004',902002);
INSERT INTO inventory.stock(id,sku_id,unit,available_qty)
VALUES ('00000000-0000-4000-8000-000000902006','00000000-0000-4000-8000-000000902005','unit',10);
INSERT INTO catalog.store_items(id,store_id,request_id,unit,price_minor,currency,sku_id,stock_id)
VALUES (902002,902002,'00000000-0000-4000-8000-000000902007','unit',100,'USD',
 '00000000-0000-4000-8000-000000902005','00000000-0000-4000-8000-000000902006');
INSERT INTO inventory.stock_lots(id,root_stock_id,code,expires_on,unit)
VALUES ('00000000-0000-4000-8000-000000902008','00000000-0000-4000-8000-000000902006','expired',
 timezone('Asia/Aden',clock_timestamp())::date-1,'unit'),
 ('00000000-0000-4000-8000-000000902009','00000000-0000-4000-8000-000000902006','valid',
 timezone('Asia/Aden',clock_timestamp())::date+1,'unit');
INSERT INTO inventory.stock_lot_balances(stock_id,lot_id,quantity)
VALUES ('00000000-0000-4000-8000-000000902006','00000000-0000-4000-8000-000000902008',7),
 ('00000000-0000-4000-8000-000000902006','00000000-0000-4000-8000-000000902009',3);
SET session_replication_role=origin;
BEGIN;
DO $$
DECLARE result bigint;
BEGIN
 result:=commerce.create_order_on_stock_typed('00000000-0000-4000-8000-000000902001',902002,
  '00000000-0000-4000-8000-000000902010',ARRAY[902002::bigint],ARRAY[4],NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);
 IF result<>-3 OR EXISTS(SELECT FROM commerce.orders WHERE request_id='00000000-0000-4000-8000-000000902010')
 THEN RAISE EXCEPTION 'Expired stock was not rejected before reservation: %',result; END IF;
 result:=commerce.create_order_on_stock_typed('00000000-0000-4000-8000-000000902001',902002,
  '00000000-0000-4000-8000-000000902011',ARRAY[902002::bigint],ARRAY[3],NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);
 IF result<=0 THEN RAISE EXCEPTION 'Eligible stock checkout failed: %',result; END IF;
 IF (SELECT quantity FROM inventory.stock_lot_balances WHERE lot_id='00000000-0000-4000-8000-000000902008')<>7
  OR (SELECT quantity FROM inventory.stock_lot_balances WHERE lot_id='00000000-0000-4000-8000-000000902009')<>0
 THEN RAISE EXCEPTION 'Checkout consumed expired stock'; END IF;
 IF commerce.create_order_on_stock_typed('00000000-0000-4000-8000-000000902001',902002,
  '00000000-0000-4000-8000-000000902012',ARRAY[902002::bigint],ARRAY[1],NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL)<>-3
 THEN RAISE EXCEPTION 'Remaining expired stock was sold'; END IF;
END $$;
ROLLBACK;
BEGIN;
UPDATE merchants.store_availability SET delivery_enabled=true WHERE store_id=902002;
DO $$
DECLARE result bigint;
BEGIN
 result:=commerce.create_order_with_tender('00000000-0000-4000-8000-000000902001',902002,
  '00000000-0000-4000-8000-000000902013',ARRAY[902002::bigint],ARRAY[1],
  'delivery',902002,'Address','Recipient','store',NULL,NULL,'FREE','wallet',false);
 IF result<>-1 OR EXISTS(SELECT FROM commerce.orders WHERE request_id='00000000-0000-4000-8000-000000902013')
  OR (SELECT redeemed_count FROM promotions.coupons WHERE id=902002)<>0
  OR (SELECT available_qty FROM inventory.stock WHERE id='00000000-0000-4000-8000-000000902006')<>10
 THEN RAISE EXCEPTION 'Zero-total delivery did not roll back completely: %',result; END IF;
 result:=commerce.create_order_with_tender('00000000-0000-4000-8000-000000902001',902002,
  '00000000-0000-4000-8000-000000902014',ARRAY[902002::bigint],ARRAY[1],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'FREE','wallet',false);
 IF result<=0 OR (SELECT total_minor FROM commerce.orders WHERE id=result)<>0
 THEN RAISE EXCEPTION 'Zero-total pickup failed: %',result; END IF;
END $$;
ROLLBACK;
