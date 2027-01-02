-- Run inside a transaction with the synthetic market and choice agreement.
DO $$
DECLARE customer uuid; shop bigint; item bigint; area bigint; rejected_key uuid:=gen_random_uuid();
 selected_key uuid:=gen_random_uuid(); result bigint; stock_before integer;
BEGIN
 SELECT provider_subject INTO STRICT customer FROM identity.identity_links WHERE person_id=7101;
 SELECT store_id INTO STRICT shop FROM merchants.store_drafts WHERE original_name='سوق الحي التجريبي';
 SELECT id INTO STRICT item FROM catalog.store_items WHERE store_id=shop ORDER BY id LIMIT 1;
 SELECT id INTO STRICT area FROM geography.service_areas WHERE name='منطقة تجربة التوصيل' AND active;
 SELECT s.available_qty INTO STRICT stock_before FROM catalog.store_items i JOIN inventory.stock s ON s.id=i.stock_id WHERE i.id=item;
 result:=commerce.create_order_with_tender(customer,shop,rejected_key,ARRAY[item],ARRAY[1],
  'delivery',area,'شارع تجريبي','عميل تجريبي','bthwani',NULL,NULL,NULL,'',false);
 IF result<>-1 OR commerce.customer_order_request(customer,rejected_key)>0 OR
  (SELECT s.available_qty FROM catalog.store_items i JOIN inventory.stock s ON s.id=i.stock_id WHERE i.id=item)<>stock_before
 THEN RAISE EXCEPTION 'Omitted payment choice created an order or changed stock: %',result; END IF;
 result:=commerce.create_order_with_tender(customer,shop,selected_key,ARRAY[item],ARRAY[1],
  'delivery',area,'شارع تجريبي','عميل تجريبي','bthwani',NULL,NULL,NULL,'wallet',false);
 IF result<=0 THEN RAISE EXCEPTION 'Explicit wallet choice rejected: %',result; END IF;
 IF commerce.create_order_with_tender(customer,shop,selected_key,ARRAY[item],ARRAY[1],
  'delivery',area,'شارع تجريبي','عميل تجريبي','bthwani',NULL,NULL,NULL,'wallet',false)<>result
 THEN RAISE EXCEPTION 'Explicit wallet replay changed order'; END IF;
END;
$$;
