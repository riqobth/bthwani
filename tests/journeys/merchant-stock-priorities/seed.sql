-- Synthetic local profile only. Historical orders are read-model fixtures.
\set ON_ERROR_STOP on
BEGIN;
DO $$
DECLARE merchant uuid; op uuid; store bigint; a bigint; b bigint; sa uuid; sb uuid;
 ca uuid; cb uuid; n integer;
BEGIN
 SELECT provider_subject INTO STRICT merchant FROM identity.identity_links WHERE person_id=1;
 SELECT provider_subject INTO STRICT op FROM identity.identity_links WHERE person_id=5;
 IF NOT EXISTS (SELECT FROM identity.people WHERE id=7101) THEN
  RAISE EXCEPTION 'Start the isolated delivery demo first';
 END IF;
 IF EXISTS (SELECT FROM merchants.stores WHERE name='متجر أولويات المخزون') THEN RETURN; END IF;
 store:=merchants.create_draft(merchant,gen_random_uuid(),'متجر أولويات المخزون');
 ASSERT merchants.save_draft(merchant,store,1,'متجر أولويات المخزون','مدينة الاختبار',
  'شارع الاختبار','مخبز','submitted')=2;
 ASSERT merchants.review_submission(op,store,2,'publish','')=3;
 a:=catalog.create_item(merchant,store,gen_random_uuid(),'خبز الأولويات','رغيف',100,'YER',2,true);
 b:=catalog.create_item(merchant,store,gen_random_uuid(),'ماء الأولويات','زجاجة',50,'YER',0,true);
 SELECT i.stock_id,s.catalog_stock_id INTO sa,ca FROM catalog.store_items i JOIN inventory.stock s ON s.id=i.stock_id WHERE i.id=a;
 SELECT i.stock_id,s.catalog_stock_id INTO sb,cb FROM catalog.store_items i JOIN inventory.stock s ON s.id=i.stock_id WHERE i.id=b;
 FOR n IN 1..3 LOOP
  INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,created_at)
   VALUES(899880000+n,gen_random_uuid(),7101,store,'completed','YER',150,statement_timestamp()-interval '1 day');
  INSERT INTO commerce.order_items(order_id,item_id,catalog_stock_id,stock_id,title,unit,unit_price_minor,quantity,line_total_minor)
   VALUES(899880000+n,a,ca,sa,'خبز الأولويات','رغيف',100,1,100);
  IF n<=2 THEN
   INSERT INTO commerce.order_items(order_id,item_id,catalog_stock_id,stock_id,title,unit,unit_price_minor,quantity,line_total_minor)
    VALUES(899880000+n,b,cb,sb,'ماء الأولويات','زجاجة',50,1,50);
  END IF;
 END LOOP;
 -- A separate owner proves the endpoint is scoped to the active Store grant.
 INSERT INTO identity.people(id) VALUES(89988);
 INSERT INTO identity.identity_links(provider_subject,person_id)
  VALUES('89988000-0000-4000-8000-000000000001',89988);
 INSERT INTO merchants.merchants(id,person_id,state) VALUES(89988,89988,'active');
 PERFORM merchants.create_draft('89988000-0000-4000-8000-000000000001',gen_random_uuid(),'متجر خارج الصلاحية');
END $$;
COMMIT;
