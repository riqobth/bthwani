-- Disposable customer-bound coupon integration fixture.
BEGIN;
-- Synthetic fixture in the disposable verification database.
SET session_replication_role=replica;
INSERT INTO identity.people(id) VALUES (932001),(932002),(932003);
INSERT INTO identity.identity_links(provider_subject,person_id)
VALUES ('00000000-0000-4000-8000-000000932001',932001),
 ('00000000-0000-4000-8000-000000932003',932003);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (932002,932002,'active');
INSERT INTO merchants.stores(id,name) VALUES (932002,'Synthetic expiry store');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES (932002,932002);
INSERT INTO merchants.store_drafts(store_id,request_id,original_name,city,address,stage,published_at)
VALUES (932002,'00000000-0000-4000-8000-000000932002','Synthetic expiry store','City','Address','published',now());
INSERT INTO merchants.store_availability(store_id,pickup_enabled,delivery_enabled) VALUES (932002,true,false);
INSERT INTO geography.cities(id,country_code,name,created_by) OVERRIDING SYSTEM VALUE VALUES (932002,'YE','Synthetic threshold checkout city',932002);
INSERT INTO geography.service_areas(id,city_id,name,created_by) OVERRIDING SYSTEM VALUE VALUES (932002,932002,'Synthetic threshold checkout area',932002);
INSERT INTO merchants.store_service_areas(store_id,service_area_id) VALUES (932002,932002);
INSERT INTO promotions.coupons(id,store_id,code,title,discount_type,discount_value,currency) OVERRIDING SYSTEM VALUE
VALUES (932002,932002,'FREE','Synthetic discount','fixed_minor',100,'USD');
INSERT INTO catalog.products(id,title,scope_store_id) OVERRIDING SYSTEM VALUE
VALUES (932003,'Synthetic item',932002);
INSERT INTO catalog.variants(id,product_id,label,gtin) OVERRIDING SYSTEM VALUE
VALUES (932004,932003,'Unit',NULL);
INSERT INTO catalog.store_skus(id,variant_id,store_id)
VALUES ('00000000-0000-4000-8000-000000932005',932004,932002);
INSERT INTO inventory.stock(id,sku_id,unit,available_qty)
VALUES ('00000000-0000-4000-8000-000000932006','00000000-0000-4000-8000-000000932005','unit',10);
INSERT INTO catalog.store_items(id,store_id,request_id,unit,price_minor,currency,sku_id,stock_id)
VALUES (932002,932002,'00000000-0000-4000-8000-000000932007','unit',100,'USD',
 '00000000-0000-4000-8000-000000932005','00000000-0000-4000-8000-000000932006');
INSERT INTO inventory.stock_lots(id,root_stock_id,code,expires_on,unit)
VALUES ('00000000-0000-4000-8000-000000932008','00000000-0000-4000-8000-000000932006','expired',
 timezone('Asia/Aden',clock_timestamp())::date-1,'unit'),
 ('00000000-0000-4000-8000-000000932009','00000000-0000-4000-8000-000000932006','valid',
 timezone('Asia/Aden',clock_timestamp())::date+1,'unit');
INSERT INTO inventory.stock_lot_balances(stock_id,lot_id,quantity)
VALUES ('00000000-0000-4000-8000-000000932006','00000000-0000-4000-8000-000000932008',7),
 ('00000000-0000-4000-8000-000000932006','00000000-0000-4000-8000-000000932009',3);
INSERT INTO identity.identity_links(provider_subject,person_id)
VALUES ('00000000-0000-4000-8000-000000932002',932002);
INSERT INTO operators.operators(id,person_id,state) VALUES (932003,932003,'active');
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (932002,932002);
UPDATE merchants.store_availability SET delivery_enabled=true WHERE store_id=932002;
UPDATE inventory.stock SET available_qty=100 WHERE id='00000000-0000-4000-8000-000000932006';
UPDATE inventory.stock_lot_balances SET quantity=CASE WHEN lot_id='00000000-0000-4000-8000-000000932009' THEN 100 ELSE 0 END
 WHERE stock_id='00000000-0000-4000-8000-000000932006';
SET session_replication_role=origin;


DO $test$
DECLARE customer uuid:='00000000-0000-4000-8000-000000932001';
 owner_id uuid:='00000000-0000-4000-8000-000000932002';
 other_id uuid:='00000000-0000-4000-8000-000000932003';
 request_id uuid:='00000000-0000-4000-8000-000000932071';
 digest bytea:=sha256(convert_to('synthetic secret','UTF8'));
 q jsonb; replay jsonb; coupon bigint; result bigint; blocked boolean;
BEGIN
 q:=promotions.issue_customer_coupon_code(customer,932002,digest);
 IF q->>'expiresAt' IS NULL THEN RAISE EXCEPTION 'Issuance failed: %',q; END IF;
 IF promotions.issue_customer_coupon_code(customer,932002,digest)<>'429'::jsonb
 THEN RAISE EXCEPTION 'Issuance throttle failed'; END IF;
 q:=promotions.create_bound_store_coupon(owner_id,932002,'PRIVATE','Private offer','fixed_minor',50,'USD',0,NULL,true,NULL,NULL,false,request_id,digest);
 coupon:=(q->>'id')::bigint;
 IF coupon IS NULL OR q->>'customerBound' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Binding failed: %',q; END IF;
 replay:=promotions.create_bound_store_coupon(owner_id,932002,'PRIVATE','Private offer','fixed_minor',50,'USD',0,NULL,true,NULL,NULL,false,request_id,digest);
 IF replay->>'id' IS DISTINCT FROM q->>'id' THEN RAISE EXCEPTION 'Replay failed'; END IF;
 IF promotions.create_bound_store_coupon(owner_id,932002,'PRIVATE','Changed','fixed_minor',50,'USD',0,NULL,true,NULL,NULL,false,request_id,digest)<>'409'::jsonb
 OR promotions.create_bound_store_coupon(owner_id,932002,'SECOND','Second','fixed_minor',50,'USD',0,NULL,true,NULL,NULL,false,gen_random_uuid(),digest)<>'409'::jsonb
 THEN RAISE EXCEPTION 'Consumed token or changed replay accepted'; END IF;
 IF promotions.validate_store_coupon(932002,'PRIVATE',200,'USD')->>'reason' IS DISTINCT FROM 'not_found'
 OR promotions.customer_coupon_validation(other_id,932002,'PRIVATE',200,'USD')->>'reason' IS DISTINCT FROM 'not_found'
 OR promotions.customer_coupon_validation(customer,932002,'PRIVATE',200,'USD')->>'discountMinor' IS DISTINCT FROM '50'
 THEN RAISE EXCEPTION 'Private validation failed'; END IF;
 blocked:=false;
 BEGIN
  INSERT INTO promotions.campaigns(store_id,coupon_id,title,starts_at,ends_at)
   VALUES(932002,coupon,'Forbidden',now(),now()+interval '1 day');
 EXCEPTION WHEN serialization_failure THEN blocked:=true; END;
 IF NOT blocked THEN RAISE EXCEPTION 'Private campaign allowed'; END IF;
 blocked:=false;
 BEGIN
  PERFORM commerce.create_order_with_tender(other_id,932002,gen_random_uuid(),ARRAY[932002::bigint],ARRAY[2],
   'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'PRIVATE','wallet',false);
 EXCEPTION WHEN serialization_failure THEN blocked:=true; END;
 IF NOT blocked THEN RAISE EXCEPTION 'Other customer redeemed'; END IF;
 result:=commerce.create_order_with_tender(customer,932002,gen_random_uuid(),ARRAY[932002::bigint],ARRAY[2],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'PRIVATE','wallet',false);
 IF result<=0 OR NOT EXISTS(SELECT FROM promotions.order_redemptions WHERE order_id=result AND coupon_id=coupon)
 THEN RAISE EXCEPTION 'Authorized redemption failed: %',result; END IF;
 IF NOT promotions.revoke_customer_coupon_code(customer,932002) THEN RAISE EXCEPTION 'Revocation failed'; END IF;
END;
$test$;
ROLLBACK;
