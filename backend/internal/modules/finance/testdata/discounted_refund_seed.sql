-- Isolated database only. The captured payment is 350 for four units priced at 100.
SET session_replication_role=replica;
INSERT INTO promotions.coupons(id,store_id,code,title,discount_type,discount_value,currency,redeemed_count)
OVERRIDING SYSTEM VALUE VALUES (901002,900104,'RETURN','Synthetic return coupon','fixed_minor',50,'USD',1);
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
VALUES (900110,'00000000-0000-4000-8000-000000000110',900102,900104,'completed','USD',350);
INSERT INTO commerce.order_items(order_id,item_id,title,unit,unit_price_minor,quantity,line_total_minor,stock_id,catalog_stock_id)
VALUES (900110,900110,'Synthetic item','unit',100,4,400,'00000000-0000-4000-8000-000000000021','00000000-0000-4000-8000-000000000022');
INSERT INTO commerce.after_delivery_reviews(order_id,reason) VALUES (900110,'damaged_item');
INSERT INTO commerce.return_inspections(order_id,item_id,quantity,received_at,received_by,condition,inspected_at,inspected_by)
VALUES (900110,900110,2,'2026-01-01 00:00Z',900101,'apparently_intact','2026-01-02 00:00Z',900101);
INSERT INTO promotions.order_redemptions(order_id,coupon_id,store_id,code,title,funding_source,discount_type,discount_value,
 currency,subtotal_minor,discount_minor,final_total_minor)
VALUES (900110,901002,900104,'RETURN','Synthetic return coupon','merchant','fixed_minor',50,'USD',400,50,350);
INSERT INTO finance.order_commission_terms(order_id,commission_bps,source,agreement_version_id)
VALUES (900110,1250,'preview_agreement','00000000-0000-4000-8000-000000000100');
INSERT INTO finance.journal_entries(id,idempotency_key,reference_type,reference_id,currency,amount_minor,settled_commission_bps)
VALUES (9001101,'order_hold:900110','order_hold',900110,'USD',350,NULL),
       (9001102,'order_settle:900110','order_settle',900110,'USD',350,1250);
INSERT INTO finance.postings(entry_id,account_id,amount_minor)
VALUES (9001101,900101,-350),(9001101,900103,350),
       (9001102,900103,-350),(9001102,900102,307),(9001102,900104,43);
SET session_replication_role=origin;
UPDATE finance.accounts SET balance_minor=balance_minor+307 WHERE id=900102;
UPDATE finance.accounts SET balance_minor=balance_minor+43 WHERE id=900104;
-- Two lines with a non-divisible discount exercise cumulative allocation.
SET session_replication_role=replica;
INSERT INTO promotions.coupons(id,store_id,code,title,discount_type,discount_value,currency,redeemed_count)
OVERRIDING SYSTEM VALUE VALUES (901003,900104,'LINES','Synthetic line coupon','fixed_minor',51,'USD',1);
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
VALUES (900111,'00000000-0000-4000-8000-000000000111',900102,900104,'completed','USD',350);
INSERT INTO commerce.order_items(order_id,item_id,title,unit,unit_price_minor,quantity,line_total_minor,stock_id,catalog_stock_id)
VALUES (900111,900111,'First item','unit',100,3,300,'00000000-0000-4000-8000-000000000021','00000000-0000-4000-8000-000000000022'),
       (900111,900112,'Second item','unit',101,1,101,'00000000-0000-4000-8000-000000000023','00000000-0000-4000-8000-000000000024');
INSERT INTO commerce.after_delivery_reviews(order_id,reason) VALUES (900111,'damaged_item');
INSERT INTO commerce.return_inspections(order_id,item_id,quantity,received_at,received_by,condition,inspected_at,inspected_by)
VALUES (900111,900111,2,'2026-01-01 00:00Z',900101,'apparently_intact','2026-01-02 00:00Z',900101),
       (900111,900112,1,'2026-01-01 00:00Z',900101,'apparently_intact','2026-01-02 00:00Z',900101);
INSERT INTO promotions.order_redemptions(order_id,coupon_id,store_id,code,title,funding_source,discount_type,discount_value,
 currency,subtotal_minor,discount_minor,final_total_minor)
VALUES (900111,901003,900104,'LINES','Synthetic line coupon','merchant','fixed_minor',51,'USD',401,51,350);
INSERT INTO finance.order_commission_terms(order_id,commission_bps,source,agreement_version_id)
VALUES (900111,1250,'preview_agreement','00000000-0000-4000-8000-000000000100');
INSERT INTO finance.journal_entries(id,idempotency_key,reference_type,reference_id,currency,amount_minor,settled_commission_bps)
VALUES (9001111,'order_hold:900111','order_hold',900111,'USD',350,NULL),
       (9001112,'order_settle:900111','order_settle',900111,'USD',350,1250);
INSERT INTO finance.postings(entry_id,account_id,amount_minor)
VALUES (9001111,900101,-350),(9001111,900103,350),
       (9001112,900103,-350),(9001112,900102,307),(9001112,900104,43);
SET session_replication_role=origin;
UPDATE finance.accounts SET balance_minor=balance_minor+307 WHERE id=900102;
UPDATE finance.accounts SET balance_minor=balance_minor+43 WHERE id=900104;
