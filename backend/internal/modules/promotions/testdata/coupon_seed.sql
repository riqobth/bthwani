-- Isolated migration verification database. Seed only unrelated dependencies.
SET session_replication_role=replica;
INSERT INTO merchants.stores(id,name) OVERRIDING SYSTEM VALUE VALUES (900104,'Synthetic coupon store');
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
SELECT n,('00000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid,900102,900104,'pending','USD',400
FROM generate_series(901001,901003) n;
INSERT INTO promotions.coupons(id,store_id,code,title,discount_type,discount_value,currency,max_redemptions) OVERRIDING SYSTEM VALUE
VALUES (901001,900104,'VERIFY','Synthetic coupon','fixed_minor',50,'USD',1);
SET session_replication_role=origin;
