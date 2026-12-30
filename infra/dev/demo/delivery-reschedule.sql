-- Prepare an assigned synthetic delivery for rescheduling. Replays preserve decisions.
DO $$
DECLARE customer uuid; captain uuid; merchant uuid; operator_subject uuid;
 shop bigint; item bigint; area bigint; purchase bigint; rev bigint; availability bigint;
 amount bigint; shift jsonb; policy jsonb;
 elapsed uuid:='00000000-0000-4000-8000-00000000d082';
 started_at timestamptz:=clock_timestamp()-interval '1 hour';
 discount_quote jsonb;
BEGIN
 SELECT provider_subject INTO STRICT customer FROM identity.identity_links WHERE person_id=7101;
 SELECT provider_subject INTO STRICT captain FROM identity.identity_links WHERE person_id=7102;
 SELECT provider_subject INTO STRICT merchant FROM identity.identity_links WHERE person_id=1;
 SELECT store_id INTO STRICT shop FROM merchants.store_drafts WHERE original_name='مخبز التجربة';
 SELECT id INTO purchase FROM commerce.orders WHERE customer_person_id=7101
  AND request_id='00000000-0000-4000-8000-00000000d080';
 IF FOUND THEN
  IF NOT EXISTS(SELECT FROM commerce.orders WHERE id=purchase AND store_id=shop)
  THEN RAISE EXCEPTION 'Conflicting rescheduling scenario'; END IF;
  RETURN;
 END IF;
 SELECT l.provider_subject INTO STRICT operator_subject FROM identity.identity_links l
 JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active' WHERE l.person_id=5;
 SELECT id INTO STRICT item FROM catalog.store_items WHERE store_id=shop ORDER BY id LIMIT 1;
 SELECT id INTO STRICT area FROM geography.service_areas WHERE name='منطقة تجربة التوصيل' AND active;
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
 IF commerce.save_checkout_attempt(customer,'00000000-0000-4000-8000-00000000d080',
   jsonb_build_object('requestId','00000000-0000-4000-8000-00000000d080','storeId',shop,
    'deliveryThresholdReview',jsonb_build_object('version',policy->'version','platformVersion',policy->'platformVersion'),
    'automaticDiscountReview',jsonb_strip_nulls(jsonb_build_object('campaignId',discount_quote#>'{discount,campaignId}',
     'code',discount_quote#>'{discount,code}','discountMinor',coalesce(discount_quote#>'{discount,discountMinor}','0'::jsonb)))))<>1
 THEN RAISE EXCEPTION 'Synthetic rescheduling checkout review failed'; END IF;
 purchase:=commerce.create_order_with_pin(customer,shop,'00000000-0000-4000-8000-00000000d080',
  ARRAY[item],ARRAY[4],'delivery',area,'شارع إرجاع تجريبي','مستلم تجريبي','bthwani',
  NULL,NULL,discount_quote#>>'{discount,code}','wallet',false,NULL,NULL);
 IF purchase<=0 THEN RAISE EXCEPTION 'Synthetic rescheduling checkout failed %',purchase; END IF;
 PERFORM commerce.close_checkout_attempt(customer,'00000000-0000-4000-8000-00000000d080');
 SELECT total_minor INTO STRICT amount FROM commerce.orders WHERE id=purchase;
 IF finance.hold_order_payment_fenced(customer,purchase,'00000000-0000-4000-8000-00000000d081',1,amount,'YER')<=0
 THEN RAISE EXCEPTION 'Synthetic rescheduling payment failed'; END IF;
 rev:=commerce.transition_store_order(merchant,shop,purchase,1,'accept');
 IF rev<1 THEN RAISE EXCEPTION 'Synthetic rescheduling acceptance failed'; END IF;
 rev:=commerce.transition_store_order(merchant,shop,purchase,rev,'mark_ready');
 IF rev<1 THEN RAISE EXCEPTION 'Synthetic rescheduling preparation failed'; END IF;
 rev:=fulfillment.act(customer,purchase,rev,'request',NULL);
 IF rev<1 THEN RAISE EXCEPTION 'Synthetic rescheduling dispatch failed'; END IF;
 rev:=fulfillment.act(captain,purchase,rev,'claim',NULL);
 IF rev<1 THEN RAISE EXCEPTION 'Synthetic rescheduling claim failed'; END IF;
 -- Seed an already-coordinated proposal whose window began before the Customer decided.
 INSERT INTO commerce.order_delivery_reschedule_proposals(
  id,order_id,store_id,expected_revision,merchant_person_id,proposed_window_start,
  proposed_window_end,currency,delivery_stage,assigned_captain_id,reason,created_at
 )
 SELECT elapsed,purchase,shop,o.revision,1,started_at,started_at+interval '2 hours',
  o.currency,d.stage,d.captain_id,'تأخر تجهيز الطلب للتجربة',started_at-interval '2 hours'
 FROM commerce.orders o JOIN fulfillment.deliveries d ON d.order_id=o.id
 WHERE o.id=purchase;
 INSERT INTO commerce.order_delivery_reschedule_coordinations(
  proposal_id,request_id,actor_person_id,captain_id,delivery_stage,confirmed,coordinated_at
 )
 SELECT elapsed,'00000000-0000-4000-8000-00000000d083',d.captain_id,d.captain_id,d.stage,
  true,started_at-interval '1 hour'
 FROM fulfillment.deliveries d WHERE d.order_id=purchase;
END;
$$;
