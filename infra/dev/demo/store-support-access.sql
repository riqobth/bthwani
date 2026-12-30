-- Prepare a completed synthetic warranty order. Owner consent remains an explicit action.
DO $$
DECLARE customer uuid; captain uuid; merchant uuid; operator_subject uuid;
 shop bigint; item bigint; area bigint; purchase bigint; rev bigint; availability bigint;
 amount bigint; receipt jsonb; shift jsonb; policy jsonb; proof text;
 discount_quote jsonb;
BEGIN
 SELECT provider_subject INTO STRICT customer FROM identity.identity_links WHERE person_id=7101;
 SELECT provider_subject INTO STRICT captain FROM identity.identity_links WHERE person_id=7102;
 SELECT provider_subject INTO STRICT merchant FROM identity.identity_links WHERE person_id=1;
 SELECT store_id INTO STRICT shop FROM merchants.store_drafts WHERE original_name='مخبز التجربة';
 SELECT id INTO purchase FROM commerce.orders WHERE customer_person_id=7101
  AND request_id='00000000-0000-4000-8000-00000000d0a0';
 IF FOUND THEN
  IF NOT EXISTS(SELECT FROM commerce.orders WHERE id=purchase AND store_id=shop)
  THEN RAISE EXCEPTION 'Conflicting custody return scenario'; END IF;
  RETURN;
 END IF;
 SELECT l.provider_subject INTO STRICT operator_subject FROM identity.identity_links l
 JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active' WHERE l.person_id=5;
 SELECT id INTO STRICT item FROM catalog.store_items WHERE store_id=shop ORDER BY id LIMIT 1;
 SELECT id INTO STRICT area FROM geography.service_areas WHERE name='منطقة تجربة التوصيل' AND active;
 IF NOT EXISTS(SELECT FROM content.store_page_events WHERE store_id=shop AND kind='warranty') THEN
  receipt:=content.change_store_page(merchant,shop,'warranty',0,'00000000-0000-4000-8000-00000000d0a3',
   'published','شروط ضمان تجريبية للصنف المحدد.','Synthetic item warranty terms.');
  IF receipt->>'status' IS DISTINCT FROM 'published' THEN RAISE EXCEPTION 'Synthetic warranty publication failed'; END IF;
 END IF;
 IF NOT EXISTS(SELECT FROM content.store_page_events WHERE store_id=shop AND kind='warranty'
   AND revision=(SELECT max(revision) FROM content.store_page_events WHERE store_id=shop AND kind='warranty')
   AND status='published') THEN RAISE EXCEPTION 'Synthetic warranty must be published'; END IF;
 IF NOT fulfillment.captain_shift_allows_assignment(7102) THEN
  IF EXISTS(SELECT FROM fulfillment.captain_shifts WHERE captain_person_id=7102 AND note='مناوبة التجربة المحلية')
  THEN RAISE EXCEPTION 'Synthetic Captain shift was changed; use a fresh isolated profile'; END IF;
  shift:=fulfillment.schedule_captain_shift(operator_subject,7102,clock_timestamp()-interval '1 hour',
   clock_timestamp()+interval '8 hours','مناوبة التجربة المحلية');
  IF shift->>'state' IS DISTINCT FROM 'scheduled' THEN RAISE EXCEPTION 'Synthetic shift scheduling failed'; END IF;
  shift:=fulfillment.transition_captain_shift(captain,(shift->>'id')::bigint,1,'start');
  IF shift->>'state' IS DISTINCT FROM 'active' THEN RAISE EXCEPTION 'Synthetic shift start failed'; END IF;
 END IF;
 SELECT availability_revision INTO STRICT availability FROM fulfillment.captains WHERE person_id=7102;
 IF (SELECT available_until IS NULL OR available_until<=clock_timestamp() FROM fulfillment.captains WHERE person_id=7102) THEN
  IF fulfillment.set_availability(captain,availability,240)<0 THEN RAISE EXCEPTION 'Synthetic Captain unavailable'; END IF;
 END IF;
 policy:=merchants.checkout_delivery_thresholds(shop);
 SELECT promotions.public_discount_quote(shop,i.price_minor*4,i.currency) INTO STRICT discount_quote FROM catalog.store_items i WHERE i.id=item;
 IF commerce.save_checkout_attempt(customer,'00000000-0000-4000-8000-00000000d0a0',
   jsonb_build_object('requestId','00000000-0000-4000-8000-00000000d0a0','storeId',shop,
    'deliveryThresholdReview',jsonb_build_object('version',policy->'version','platformVersion',policy->'platformVersion'),
    'automaticDiscountReview',jsonb_strip_nulls(jsonb_build_object('campaignId',discount_quote#>'{discount,campaignId}',
     'code',discount_quote#>'{discount,code}','discountMinor',coalesce(discount_quote#>'{discount,discountMinor}','0'::jsonb)))))<>1
 THEN RAISE EXCEPTION 'Synthetic custody checkout review failed'; END IF;
 purchase:=commerce.create_order_with_pin(customer,shop,'00000000-0000-4000-8000-00000000d0a0',
  ARRAY[item],ARRAY[4],'delivery',area,'شارع إرجاع تجريبي','مستلم تجريبي','bthwani',
  NULL,NULL,discount_quote#>>'{discount,code}','wallet',false,NULL,NULL);
 IF purchase<=0 THEN RAISE EXCEPTION 'Synthetic custody checkout failed %',purchase; END IF;
 PERFORM commerce.close_checkout_attempt(customer,'00000000-0000-4000-8000-00000000d0a0');
 SELECT total_minor INTO STRICT amount FROM commerce.orders WHERE id=purchase;
 IF finance.hold_order_payment_fenced(customer,purchase,'00000000-0000-4000-8000-00000000d0a1',1,amount,'YER')<=0
 THEN RAISE EXCEPTION 'Synthetic custody payment failed'; END IF;
 rev:=commerce.transition_store_order(merchant,shop,purchase,1,'accept');
 IF rev<1 THEN RAISE EXCEPTION 'Synthetic custody acceptance failed'; END IF;
 rev:=commerce.transition_store_order(merchant,shop,purchase,rev,'mark_ready');
 IF rev<1 THEN RAISE EXCEPTION 'Synthetic custody preparation failed'; END IF;
 rev:=fulfillment.act(customer,purchase,rev,'request',NULL);
 IF rev<1 THEN RAISE EXCEPTION 'Synthetic custody dispatch failed'; END IF;
 rev:=fulfillment.act(captain,purchase,rev,'claim',NULL);
 IF rev<1 THEN RAISE EXCEPTION 'Synthetic custody claim failed'; END IF;
 rev:=fulfillment.transition(merchant,purchase,rev,'authorize',shop);
 IF rev<1 THEN RAISE EXCEPTION 'Synthetic custody authorization failed'; END IF;
 rev:=fulfillment.act(captain,purchase,rev,'pickup',NULL);
 IF rev<1 THEN RAISE EXCEPTION 'Synthetic custody pickup failed'; END IF;
 SELECT handoff_code INTO STRICT proof FROM fulfillment.deliveries WHERE order_id=purchase AND stage='picked_up';
 rev:=fulfillment.act(customer,purchase,rev,'receive',proof);
 IF rev<1 THEN RAISE EXCEPTION 'Synthetic warranty receipt failed'; END IF;
 receipt:=support.create_case(customer,purchase,'00000000-0000-4000-8000-00000000d0a2',
  'طلب ضمان تجريبي','أحتاج مراجعة ضمان الصنف المحدد.',item);
 IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' OR receipt->>'warrantyPolicyRevision' IS NULL
 THEN RAISE EXCEPTION 'Synthetic warranty case failed: %',receipt; END IF;
END;
$$;
