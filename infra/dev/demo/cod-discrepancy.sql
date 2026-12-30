-- Local synthetic COD journey. All setup is atomic. Replay preserves subsequent
-- Captain reports, collections and operator decisions.
DO $$
DECLARE
 customer uuid; captain uuid; merchant uuid; op uuid; shop bigint; item bigint; variant bigint;
 category bigint; city bigint; area bigint; purchase bigint; rev bigint; availability bigint;
 amount bigint; shift jsonb; policy jsonb; offer jsonb; receipt jsonb; proof text;
 version uuid:=gen_random_uuid(); wallet_ref uuid:=gen_random_uuid(); transfer_ref uuid:=gen_random_uuid();
 discount_quote jsonb; request uuid; n integer; temporary_grant boolean:=false;
BEGIN
 SELECT provider_subject INTO STRICT customer FROM identity.identity_links WHERE person_id=7101;
 SELECT provider_subject INTO STRICT captain FROM identity.identity_links WHERE person_id=7102;
 SELECT provider_subject INTO STRICT merchant FROM identity.identity_links WHERE person_id=1;
 SELECT l.provider_subject INTO STRICT op FROM identity.identity_links l
  JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active' WHERE l.person_id=5;
 SELECT store_id INTO shop FROM merchants.store_drafts WHERE original_name='متجر تجربة فروق النقد';
 IF FOUND THEN
  IF (SELECT count(*) FROM commerce.orders WHERE store_id=shop AND customer_person_id=7101
    AND request_id IN ('00000000-0000-4000-8000-00000000d091','00000000-0000-4000-8000-00000000d092',
                       '00000000-0000-4000-8000-00000000d093'))<>3
  THEN RAISE EXCEPTION 'Conflicting COD scenario; use a fresh isolated profile'; END IF;
  RETURN;
 END IF;
 SELECT id INTO STRICT category FROM merchants.discovery_categories
  WHERE name_ar='فئة مخبز التجربة المحلية' AND destination='stores' AND active;
 SELECT id INTO STRICT city FROM geography.cities WHERE name='مدينة تجربة التوصيل';
 SELECT id INTO STRICT area FROM geography.service_areas WHERE name='منطقة تجربة التوصيل' AND active;
 SELECT s.variant_id INTO STRICT variant FROM catalog.store_skus s
  JOIN merchants.store_drafts d ON d.store_id=s.store_id AND d.original_name='مخبز التجربة'
  ORDER BY s.variant_id LIMIT 1;
 shop:=merchants.create_draft(merchant,gen_random_uuid(),'متجر تجربة فروق النقد');
 IF shop<=0 OR merchants.save_categorized_draft(merchant,shop,1,'متجر تجربة فروق النقد',
  'مدينة تجريبية','شارع تجريبي',category,'submitted')<>2
  OR merchants.review_submission(op,shop,2,'publish','')<>3
 THEN RAISE EXCEPTION 'COD scenario Store creation failed'; END IF;
 offer:=catalog.create_catalogue_offer(merchant,shop,variant,gen_random_uuid(),'رغيف',300,'YER',20,true);
 IF jsonb_typeof(offer) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'COD scenario offer failed'; END IF;
 item:=(offer->>'itemId')::bigint;
 IF merchants.set_store_availability_with_city(merchant,shop,1,true,'',true,true,
  NULL,NULL,NULL,ARRAY[area],false,true,city,'delivery_only')<>2
 THEN RAISE EXCEPTION 'COD scenario destination failed'; END IF;
 IF NOT fulfillment.captain_shift_allows_assignment(7102) THEN
  IF EXISTS(SELECT FROM fulfillment.captain_shifts WHERE captain_person_id=7102 AND note='مناوبة التجربة المحلية')
  THEN RAISE EXCEPTION 'Synthetic Captain shift was changed; use a fresh isolated profile'; END IF;
  shift:=fulfillment.schedule_captain_shift(op,7102,clock_timestamp()-interval '1 hour',
   clock_timestamp()+interval '8 hours','مناوبة التجربة المحلية');
  IF shift->>'state' IS DISTINCT FROM 'scheduled' THEN RAISE EXCEPTION 'COD shift scheduling failed'; END IF;
  shift:=fulfillment.transition_captain_shift(captain,(shift->>'id')::bigint,1,'start');
  IF shift->>'state' IS DISTINCT FROM 'active' THEN RAISE EXCEPTION 'COD shift start failed'; END IF;
 END IF;
 SELECT availability_revision INTO STRICT availability FROM fulfillment.captains WHERE person_id=7102;
 IF (SELECT available_until IS NULL OR available_until<=clock_timestamp() FROM fulfillment.captains WHERE person_id=7102)
  AND fulfillment.set_availability(captain,availability,240)<0 THEN RAISE EXCEPTION 'COD Captain unavailable'; END IF;
 -- Fund the Customer through the synthetic provider, then earn Captain
 -- coverage through a completed delivery and a real tip operation.
 INSERT INTO finance.synthetic_wallet_bindings(provider,wallet_ref,role,person_id,merchant_id)
 VALUES('synthetic-a',wallet_ref,'customer',7101,NULL);
 receipt:=finance.reconcile_synthetic_topup(op,'synthetic-a',transfer_ref,wallet_ref,'confirmed','YER',50000,0,50000);
 IF receipt->>'status' IS DISTINCT FROM 'confirmed' THEN RAISE EXCEPTION 'COD topup failed'; END IF;
 FOR n IN 0..2 LOOP
  request:=('00000000-0000-4000-8000-00000000d09'||(n+1)::text)::uuid;
  IF n=1 THEN
   IF NOT EXISTS(SELECT FROM finance.synthetic_captain_pay_policies WHERE currency='YER') THEN
    INSERT INTO finance.synthetic_captain_pay_approvers(person_id,enabled) VALUES(5,true)
     ON CONFLICT DO NOTHING;
    temporary_grant:=FOUND;
    receipt:=finance.approve_captain_pay_policy(op,'00000000-0000-4000-8000-00000000d094','YER',100);
    IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'COD pay policy failed'; END IF;
    IF temporary_grant THEN DELETE FROM finance.synthetic_captain_pay_approvers WHERE person_id=5; END IF;
   END IF;
   -- The project has no public agreement-publication command for synthetic
   -- previews. Record consent, independent review and activation explicitly.
   INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,
    collector,payment_mode,rounding,effective,scope)
   VALUES(version,shop,'YER',500,'order_total','platform','cash','truncate_minor',
    tstzrange('2020-01-01','2100-01-01','[)'),'synthetic_preview');
   IF coalesce(finance.consent_merchant_agreement_version(merchant,shop,version),'00000000-0000-0000-0000-000000000000'::uuid)='00000000-0000-0000-0000-000000000000'::uuid
   THEN RAISE EXCEPTION 'COD agreement consent failed'; END IF;
   INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
    VALUES(version,1,5,gen_random_uuid());
   INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
    SELECT id,store_id,currency,effective,5,gen_random_uuid() FROM finance.store_agreement_versions WHERE id=version;
  END IF;
  policy:=merchants.checkout_delivery_thresholds(shop);
  SELECT promotions.public_discount_quote(shop,i.price_minor*2,i.currency) INTO STRICT discount_quote FROM catalog.store_items i WHERE i.id=item;
  IF commerce.save_checkout_attempt(customer,request,jsonb_build_object('requestId',request,'storeId',shop,
   'deliveryThresholdReview',jsonb_build_object('version',policy->'version','platformVersion',policy->'platformVersion'),
   'automaticDiscountReview',jsonb_strip_nulls(jsonb_build_object('campaignId',discount_quote#>'{discount,campaignId}',
    'code',discount_quote#>'{discount,code}','discountMinor',coalesce(discount_quote#>'{discount,discountMinor}','0'::jsonb)))))<>1
  THEN RAISE EXCEPTION 'COD checkout review failed'; END IF;
  purchase:=commerce.create_order_with_pin(customer,shop,request,ARRAY[item],ARRAY[2],'delivery',area,
   'شارع تجربة النقد','مستلم تجريبي','bthwani',NULL,NULL,discount_quote#>>'{discount,code}',
   CASE WHEN n=0 THEN 'wallet' ELSE 'cash' END,n<>0,NULL,NULL);
  IF purchase<=0 THEN RAISE EXCEPTION 'COD checkout failed %',purchase; END IF;
  PERFORM commerce.close_checkout_attempt(customer,request);
  IF n=0 THEN
   SELECT total_minor INTO STRICT amount FROM commerce.orders WHERE id=purchase;
   IF finance.hold_order_payment_fenced(customer,purchase,gen_random_uuid(),1,amount,'YER')<=0
   THEN RAISE EXCEPTION 'COD funding order payment failed'; END IF;
  END IF;
  rev:=commerce.transition_store_order(merchant,shop,purchase,1,'accept');
  IF rev<1 THEN RAISE EXCEPTION 'COD order acceptance failed'; END IF;
  rev:=commerce.transition_store_order(merchant,shop,purchase,rev,'mark_ready');
  IF rev<1 THEN RAISE EXCEPTION 'COD order preparation failed'; END IF;
  rev:=fulfillment.act(customer,purchase,rev,'request',NULL);
  IF rev<1 THEN RAISE EXCEPTION 'COD dispatch failed'; END IF;
  rev:=fulfillment.act(captain,purchase,rev,'claim',NULL);
  IF rev<1 THEN RAISE EXCEPTION 'COD assignment failed'; END IF;
  rev:=fulfillment.transition(merchant,purchase,rev,'authorize',shop);
  IF rev<1 THEN RAISE EXCEPTION 'COD authorization failed'; END IF;
  rev:=fulfillment.act(captain,purchase,rev,'pickup',NULL);
  IF rev<1 THEN RAISE EXCEPTION 'COD pickup failed'; END IF;
  SELECT handoff_code INTO STRICT proof FROM fulfillment.deliveries WHERE order_id=purchase;
  rev:=fulfillment.act(customer,purchase,rev,'receive',proof);
  IF rev<1 THEN RAISE EXCEPTION 'COD delivery failed'; END IF;
  IF n=0 THEN
   receipt:=finance.give_captain_tip(customer,'delivery',purchase,gen_random_uuid(),10000,'YER');
   IF (receipt#>>'{tip,amountMinor}')::bigint IS DISTINCT FROM 10000
   THEN RAISE EXCEPTION 'COD Captain coverage funding failed %',receipt; END IF;
  END IF;
 END LOOP;
END;
$$;
