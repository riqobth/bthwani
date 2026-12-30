-- Initialize local synthetic plan versions once, using actual published marketplace Stores.
WITH stores AS (
 SELECT store_id FROM merchants.store_drafts WHERE stage='published' AND marketplace_consent IS TRUE ORDER BY store_id LIMIT 3
), inserted AS (
 INSERT INTO promotions.synthetic_delivery_plan_versions(plan_key,revision,label,price,deliveries,days,minimum,fee,cost,published)
 SELECT v.key,1,v.label,v.price,v.deliveries,v.days,v.minimum,400,250,true
 FROM (VALUES ('basic','الباقة الأساسية',1200,4,30,0),
 ('plus','باقة بلس',1800,6,30,2000),('gold','الباقة الذهبية',3000,12,90,2000))
 v(key,label,price,deliveries,days,minimum)
 WHERE EXISTS(SELECT FROM stores) ON CONFLICT DO NOTHING RETURNING plan_key,revision
)
INSERT INTO promotions.synthetic_delivery_plan_stores(plan_key,revision,store_id)
 SELECT i.plan_key,i.revision,s.store_id FROM inserted i CROSS JOIN stores s;
