\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (92601),(92602),(92603);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('92601000-0000-4000-8000-000000000001',92601),
 ('92602000-0000-4000-8000-000000000002',92602),
 ('92603000-0000-4000-8000-000000000003',92603);
INSERT INTO operators.operators(id,person_id,state) VALUES(92601,92601,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES(92602,92602,'active'),(92603,92603,'active');
DO $$
DECLARE op uuid:='92601000-0000-4000-8000-000000000001';
 m uuid:='92602000-0000-4000-8000-000000000002';
 other uuid:='92603000-0000-4000-8000-000000000003';
 store bigint; item bigint; city bigint; area bigint; stock_key uuid; branch uuid:=gen_random_uuid();
 ship uuid; rev bigint; result jsonb;
BEGIN
 city:=geography.create_city(op,'YE','مدينة تعارض الوحدة');
 area:=geography.create_service_area(op,city,'منطقة تعارض الوحدة');
 store:=merchants.create_draft(m,gen_random_uuid(),'متجر تعارض الوحدة');
 PERFORM merchants.save_draft(m,store,1,'متجر تعارض الوحدة','عدن','شارع','بقالة','submitted');
 PERFORM merchants.review_submission(op,store,2,'publish','');
 item:=catalog.create_item(m,store,gen_random_uuid(),'صنف تعارض الوحدة','قطعة',100,'YER',10,true);
 SELECT stock_id INTO stock_key FROM catalog.store_items WHERE id=item;
 PERFORM merchants.save_store_branch(m,store,branch,0,'فرع','شارع',area,true);
 result:=inventory.record_stock_shipment(m,store,item,gen_random_uuid(),NULL,stock_key,branch,'dispatch',4,'unit-test');
 ship:=(result->>'id')::uuid;
 SELECT revision INTO rev FROM catalog.store_items WHERE id=item;
 ASSERT catalog.update_item(m,store,item,rev,'صنف تعارض الوحدة','كيس',100,'YER',6,true)=-1;
 ASSERT (SELECT unit='قطعة' AND revision=rev FROM catalog.store_items WHERE id=item);
 ASSERT (SELECT unit='قطعة' AND available_qty=6 FROM inventory.stock WHERE id=stock_key);
 ASSERT catalog.update_item(other,store,item,rev,'صنف تعارض الوحدة','كيس',100,'YER',6,true)=0;
 ASSERT catalog.update_item(m,store,item,rev,'صنف تعارض الوحدة','قطعة',110,'YER',6,true)>0;
 result:=inventory.record_stock_shipment(m,store,item,gen_random_uuid(),ship,NULL,NULL,'loss',3,'partial');
 ASSERT jsonb_typeof(result)='object';
 SELECT revision INTO rev FROM catalog.store_items WHERE id=item;
 ASSERT catalog.update_item(m,store,item,rev,'صنف تعارض الوحدة','كيس',110,'YER',6,true)=-1;
 result:=inventory.record_stock_shipment(m,store,item,gen_random_uuid(),ship,NULL,NULL,'loss',1,'complete');
 ASSERT jsonb_typeof(result)='object';
 SELECT revision INTO rev FROM catalog.store_items WHERE id=item;
 ASSERT catalog.update_item(m,store,item,rev,'صنف تعارض الوحدة','كيس',110,'YER',6,true)>0;
 ASSERT (SELECT unit='كيس' FROM inventory.stock WHERE id=stock_key);
END;
$$;
ROLLBACK;
