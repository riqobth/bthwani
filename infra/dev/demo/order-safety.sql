-- Explicit synthetic scenario. Existing decisions and order changes survive replay.
DO $$
DECLARE customer uuid; operator_id uuid; shop bigint; offer bigint; target bigint; amount bigint; receipt jsonb; discount_quote jsonb;
BEGIN
 SELECT provider_subject INTO STRICT customer FROM identity.identity_links WHERE person_id=7101;
 SELECT l.provider_subject INTO STRICT operator_id FROM identity.identity_links l
  JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active' WHERE l.person_id=5;
 SELECT store_id INTO STRICT shop FROM merchants.store_drafts WHERE original_name='مخبز التجربة';
 SELECT id INTO STRICT offer FROM catalog.store_items WHERE store_id=shop ORDER BY id LIMIT 1;
 SELECT id INTO target FROM commerce.orders WHERE customer_person_id=7101
  AND request_id='00000000-0000-4000-8000-00000000d043';
 IF FOUND THEN
  IF NOT EXISTS(SELECT FROM commerce.orders WHERE id=target AND store_id=shop) THEN
   RAISE EXCEPTION 'Conflicting synthetic safety order'; END IF;
  RETURN;
 END IF;
 SELECT promotions.public_discount_quote(shop,i.price_minor,i.currency) INTO STRICT discount_quote
  FROM catalog.store_items i WHERE i.id=offer;
 IF commerce.save_checkout_attempt(customer,'00000000-0000-4000-8000-00000000d043',
  jsonb_build_object('requestId','00000000-0000-4000-8000-00000000d043','storeId',shop,
   'automaticDiscountReview',jsonb_strip_nulls(jsonb_build_object('campaignId',discount_quote#>'{discount,campaignId}',
    'code',discount_quote#>'{discount,code}','discountMinor',coalesce(discount_quote#>'{discount,discountMinor}','0'::jsonb)))))<>1
 THEN RAISE EXCEPTION 'Synthetic safety review failed'; END IF;
 target:=commerce.create_order_with_tender(customer,shop,'00000000-0000-4000-8000-00000000d043',
  ARRAY[offer],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,discount_quote#>>'{discount,code}','wallet',false);
 PERFORM commerce.close_checkout_attempt(customer,'00000000-0000-4000-8000-00000000d043');
 IF target<=0 THEN RAISE EXCEPTION 'Synthetic safety checkout failed %',target; END IF;
 SELECT total_minor INTO STRICT amount FROM commerce.orders WHERE id=target;
 IF finance.hold_order_payment_fenced(customer,target,'00000000-0000-4000-8000-00000000d044',1,amount,'YER')<=0
 THEN RAISE EXCEPTION 'Synthetic safety payment failed'; END IF;
 receipt:=commerce.command_order_safety(operator_id,target,0,'00000000-0000-4000-8000-00000000d045',
  'hold','مراجعة سلامة تجريبية');
 IF receipt->>'version' IS DISTINCT FROM '1' THEN RAISE EXCEPTION 'Synthetic safety hold failed'; END IF;
END;
$$;
