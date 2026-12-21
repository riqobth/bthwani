\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (97501),(97502),(97503);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('97501000-0000-4000-8000-000000000001',97501),
 ('97502000-0000-4000-8000-000000000001',97502),
 ('97503000-0000-4000-8000-000000000001',97503);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (97502,97502,'active');
DO $$
DECLARE
 merchant uuid:='97502000-0000-4000-8000-000000000001';
 target bigint; item bigint; stock uuid; catalog_stock uuid; doc jsonb;
BEGIN
 target:=merchants.create_draft(merchant,'97502000-0000-4000-8000-000000000002','متجر الاختبار');
 item:=catalog.create_item(merchant,target,'97502000-0000-4000-8000-000000000003','صنف حالي','حبة',50,'YER',10,true);
 SELECT i.stock_id,s.catalog_stock_id INTO stock,catalog_stock
 FROM catalog.store_items i JOIN inventory.stock s ON s.id=i.stock_id WHERE i.id=item;
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
 VALUES (9750101,'97501000-0000-4000-8000-000000000011',97501,target,'pending','YER',50);
 INSERT INTO commerce.order_items(order_id,item_id,catalog_stock_id,stock_id,title,unit,unit_price_minor,quantity,line_total_minor)
 VALUES (9750101,item,catalog_stock,stock,'صنف وقت الشراء','حبة',0,2,0);
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 SELECT to_jsonb(v) INTO doc FROM commerce.operator_order_items v WHERE order_id=9750101;
 ASSERT doc->>'title'='صنف وقت الشراء' AND doc->>'unit_price_minor'='0' AND doc->>'quantity'='2';
 ASSERT NOT (doc ?| ARRAY['customer_person_id','delivery_address','recipient_name','stock_id','request_id']);
 ASSERT NOT has_table_privilege('scope_runtime','commerce.order_items','SELECT,INSERT,UPDATE,DELETE');
 ASSERT NOT has_table_privilege('scope_runtime','commerce.operator_order_items','INSERT,UPDATE,DELETE');
 ASSERT (SELECT count(*) FROM commerce.operator_order_items WHERE order_id=9750102)=0;
END;
$$;
ROLLBACK;
