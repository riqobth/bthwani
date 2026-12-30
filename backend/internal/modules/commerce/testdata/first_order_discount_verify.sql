-- Disposable first-order eligibility integration fixture.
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

UPDATE promotions.coupons SET first_order_only=true WHERE id=926002;
INSERT INTO promotions.coupons(id,store_id,code,title,discount_type,discount_value,currency,first_order_only)
 OVERRIDING SYSTEM VALUE VALUES
 (926011,926002,'FIRST60','First purchase','fixed_minor',60,'USD',true),
 (926012,926002,'EVERY40','Every purchase','fixed_minor',40,'USD',false);
INSERT INTO promotions.campaigns(id,store_id,coupon_id,title,starts_at,ends_at)
 OVERRIDING SYSTEM VALUE VALUES
 (926011,926002,926011,'First purchase',now()-interval '1 hour',now()+interval '1 day'),
 (926012,926002,926012,'Every purchase',now()-interval '1 hour',now()+interval '1 day');
DO $test$
DECLARE customer uuid:='00000000-0000-4000-8000-000000926001'; req uuid:='00000000-0000-4000-8000-000000926071';
 q jsonb; first_order bigint; repeated bigint; blocked boolean:=false; next_order bigint;
BEGIN
 IF NOT promotions.first_order_eligible(926001,926002,'store')
  OR promotions.first_order_eligible(NULL,926002,'store') THEN RAISE EXCEPTION 'Initial eligibility failed'; END IF;
 IF promotions.validate_store_coupon(926002,'FREE',200,'USD')->>'reason' IS DISTINCT FROM 'not_found'
  OR promotions.customer_coupon_validation(customer,926002,'FREE',200,'USD')->>'firstOrderOnly' IS DISTINCT FROM 'true'
  OR promotions.customer_coupon_validation('00000000-0000-4000-8000-000000926999',926002,'FREE',200,'USD')<>'401'::jsonb
 THEN RAISE EXCEPTION 'Private validation or identity failed'; END IF;
 q:=promotions.public_discount_quote(926002,200,'USD');
 IF q#>>'{discount,code}' IS DISTINCT FROM 'EVERY40' THEN RAISE EXCEPTION 'Anonymous ranking leaked: %',q; END IF;
 q:=promotions.customer_discount_quote(customer,926002,200,'USD');
 IF q#>>'{discount,code}' IS DISTINCT FROM 'FIRST60' THEN RAISE EXCEPTION 'Customer ranking failed: %',q; END IF;
 IF (SELECT first_order_only FROM promotions.public_campaigns WHERE id=926011) IS DISTINCT FROM true
 THEN RAISE EXCEPTION 'Public terms missing'; END IF;
 first_order:=commerce.create_order_with_tender(customer,926002,req,ARRAY[926002::bigint],ARRAY[2],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'FREE','wallet',false);
 IF first_order<=0 OR NOT EXISTS(SELECT FROM promotions.order_redemptions
  WHERE order_id=first_order AND first_order_scope='store') THEN RAISE EXCEPTION 'Claim failed: %',first_order; END IF;
 repeated:=commerce.create_order_with_tender(customer,926002,req,ARRAY[926002::bigint],ARRAY[2],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'FREE','wallet',false);
 IF repeated<>first_order THEN RAISE EXCEPTION 'Replay failed'; END IF;
 IF promotions.first_order_eligible(926001,926002,'store')
  OR NOT promotions.first_order_eligible(926001,926099,'store')
  OR promotions.first_order_eligible(926001,926099,'platform') THEN RAISE EXCEPTION 'Scope isolation failed'; END IF;
 q:=promotions.customer_discount_quote(customer,926002,200,'USD');
 IF q#>>'{discount,code}' IS DISTINCT FROM 'EVERY40' THEN RAISE EXCEPTION 'Fallback failed: %',q; END IF;
 IF promotions.customer_coupon_validation(customer,926002,'FREE',200,'USD')->>'reason' IS DISTINCT FROM 'not_found'
 THEN RAISE EXCEPTION 'Reserved private coupon was visible'; END IF;
 BEGIN
  PERFORM commerce.create_order_with_tender(customer,926002,gen_random_uuid(),ARRAY[926002::bigint],ARRAY[1],
   'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'FREE','wallet',false);
 EXCEPTION WHEN serialization_failure THEN blocked:=true;
 END;
 IF NOT blocked THEN RAISE EXCEPTION 'Competing claim accepted'; END IF;
 -- Simulate the durable cancellation and run the canonical coupon release.
 PERFORM set_config('session_replication_role','replica',true);
 UPDATE commerce.orders SET status='cancelled' WHERE id=first_order;
 PERFORM set_config('session_replication_role','origin',true);
 IF NOT promotions.release_order_coupon(first_order) THEN RAISE EXCEPTION 'Coupon release failed'; END IF;
 IF NOT promotions.first_order_eligible(926001,926002,'store') THEN RAISE EXCEPTION 'Cancellation did not release eligibility'; END IF;
 next_order:=commerce.create_order_with_tender(customer,926002,gen_random_uuid(),ARRAY[926002::bigint],ARRAY[1],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'FREE','wallet',false);
 IF next_order<=0 THEN RAISE EXCEPTION 'Reclaim failed'; END IF;
 PERFORM set_config('session_replication_role','replica',true);
 UPDATE commerce.orders SET status='completed' WHERE id=next_order;
 PERFORM set_config('session_replication_role','origin',true);
 IF promotions.first_order_eligible(926001,926002,'store') THEN RAISE EXCEPTION 'Completed purchase forgotten'; END IF;
END;
$test$;
ROLLBACK;
