-- Isolated contract fixture. Foreign keys are bypassed only for the unrelated
-- identity, Store and inventory records. All tested rows retain their checks.
SET session_replication_role=replica;
INSERT INTO identity.identity_links(provider_subject,person_id)
VALUES ('00000000-0000-4000-8000-000000000001',900001);
INSERT INTO operators.operators(id,person_id,state) VALUES (900001,900001,'active');
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
VALUES
 (900001,'00000000-0000-4000-8000-000000000011',900002,900003,'completed','USD',400),
 (900002,'00000000-0000-4000-8000-000000000012',900002,900003,'completed','USD',500);
INSERT INTO commerce.order_items(order_id,item_id,title,unit,unit_price_minor,quantity,line_total_minor,stock_id,catalog_stock_id)
VALUES
 (900001,900001,'Synthetic item','unit',100,4,400,'00000000-0000-4000-8000-000000000021','00000000-0000-4000-8000-000000000022'),
 (900002,900002,'Synthetic measured item','g',500,1,500,'00000000-0000-4000-8000-000000000023','00000000-0000-4000-8000-000000000024');
INSERT INTO commerce.after_delivery_reviews(order_id,reason) VALUES (900001,'damaged_item'),(900002,'wrong_item');
INSERT INTO commerce.return_inspections(order_id,item_id,quantity,received_at,received_by,condition,inspected_at,inspected_by)
VALUES
 (900001,900001,2,'2026-01-01 00:00Z',900001,'apparently_intact','2026-01-02 00:00Z',900001),
 (900002,900002,1,'2026-01-01 00:00Z',900001,'damaged','2026-01-03 00:00Z',900001);
INSERT INTO commerce.order_measured_quantities(order_id,item_id,kind,requested_base,basis_base,rate_minor,currency,offer_revision,amount_minor)
VALUES (900002,900002,'mass',500,1000,1000,'USD',1,500);
INSERT INTO commerce.measured_return_receipts(order_id,item_id,kind,received_base)
VALUES (900002,900002,'mass',500);
