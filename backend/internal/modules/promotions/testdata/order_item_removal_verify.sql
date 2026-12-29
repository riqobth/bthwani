-- Captured percentage and fixed discounts are evaluated against remaining lines.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.people(id) VALUES(920001);
INSERT INTO merchants.stores(id,name) VALUES(920010,'Synthetic promotion store');
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
VALUES(920101,'00000000-0000-4000-8000-000000920101',920001,920010,'accepted','XTS',900),
 (920102,'00000000-0000-4000-8000-000000920102',920001,920010,'accepted','XTS',800);
INSERT INTO commerce.order_items(order_id,item_id,title,unit,unit_price_minor,quantity,line_total_minor,stock_id,catalog_stock_id)
SELECT n,n,'Synthetic','unit',1000,1,1000,'00000000-0000-4000-8000-000000920021',
 '00000000-0000-4000-8000-000000920022' FROM generate_series(920101,920102) n;
INSERT INTO promotions.coupons(id,store_id,code,title,discount_type,discount_value,currency)
OVERRIDING SYSTEM VALUE VALUES (920001,920010,'PERCENT','Synthetic','percent_bps',1000,NULL),
 (920002,920010,'FIXED','Synthetic','fixed_minor',200,'XTS');
INSERT INTO promotions.order_redemptions(order_id,coupon_id,store_id,code,title,funding_source,discount_type,
 discount_value,currency,subtotal_minor,discount_minor,final_total_minor)
VALUES(920101,920001,920010,'PERCENT','Synthetic','merchant','percent_bps',1000,'XTS',1000,100,900),
 (920102,920002,920010,'FIXED','Synthetic','merchant','fixed_minor',200,'XTS',1000,200,800);
SET LOCAL session_replication_role=origin;
DO $$
BEGIN
 IF (promotions.order_item_removal_economics(920101,500)->>'discountMinor')::bigint IS DISTINCT FROM 50::bigint
  OR (promotions.order_item_removal_economics(920102,500)->>'discountMinor')::bigint IS DISTINCT FROM 200::bigint
  OR (promotions.order_item_removal_economics(920102,150)->>'discountMinor')::bigint IS DISTINCT FROM 150::bigint
 THEN RAISE EXCEPTION 'Captured coupon terms were not applied to the remaining subtotal'; END IF;
END $$;
ROLLBACK;
