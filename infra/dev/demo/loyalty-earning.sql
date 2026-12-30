-- Complete and settle one synthetic Store order. Loyalty is awarded by the owning settlement triggers.
DO $$
DECLARE customer uuid; captain uuid; merchant uuid; operator_subject uuid;
 shop bigint; item bigint; area bigint; purchase bigint; rev bigint; availability bigint;
 wallet uuid; amount bigint; receipt jsonb; shift jsonb; policy jsonb; proof text; program jsonb;
 discount_quote jsonb;
BEGIN
 SELECT provider_subject INTO STRICT customer FROM identity.identity_links WHERE person_id=7101;
 SELECT provider_subject INTO STRICT captain FROM identity.identity_links WHERE person_id=7102;
 SELECT provider_subject INTO STRICT merchant FROM identity.identity_links WHERE person_id=1;
 SELECT store_id INTO STRICT shop FROM merchants.store_drafts WHERE original_name='مخبز التجربة';
 SELECT id INTO purchase FROM commerce.orders WHERE customer_person_id=7101
  AND request_id='00000000-0000-4000-8000-00000000d0b0';
 IF FOUND THEN
  IF NOT EXISTS(SELECT FROM commerce.orders WHERE id=purchase AND store_id=shop)
  THEN RAISE EXCEPTION 'Conflicting loyalty scenario'; END IF;
  IF NOT EXISTS(SELECT FROM promotions.completed_loyalty_earnings WHERE order_id=purchase AND outcome='earned' AND points>0)
  THEN RAISE EXCEPTION 'Existing loyalty scenario lacks an earned receipt; preserve it for review'; END IF;
  RETURN;
 END IF;
 SELECT l.provider_subject INTO STRICT operator_subject FROM identity.identity_links l
 JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active' WHERE l.person_id=5;
 SELECT i.id INTO STRICT item FROM catalog.store_items i JOIN inventory.stock st ON st.id=i.stock_id
 WHERE i.store_id=shop AND i.available AND i.price_minor>0
 AND NOT EXISTS(SELECT FROM inventory.variable_sale_units v WHERE v.stock_id=st.id)
 AND inventory.saleable_lot_qty(st.id,st.available_qty)>=2
 AND (i.purchase_limit IS NULL OR i.purchase_limit>=2)
 ORDER BY i.price_minor DESC,i.id LIMIT 1;
 SELECT id INTO STRICT area FROM geography.service_areas WHERE name='منطقة تجربة التوصيل' AND active;
 -- Do not override a later owner decision or silently award overlapping programs.
 IF EXISTS(SELECT FROM (
  SELECT DISTINCT ON (program_scope,coalesce(store_id,0)) * FROM promotions.loyalty_program_revisions
  WHERE program_scope='platform' AND store_id IS NULL
  ORDER BY program_scope,coalesce(store_id,0),revision DESC
 ) p WHERE p.active AND shop=ANY(p.eligible_store_ids))
 THEN RAISE EXCEPTION 'Synthetic Store overlaps the active platform loyalty program'; END IF;
 program:=promotions.read_loyalty_program(merchant,'store',shop);
 IF program->>'active' IS DISTINCT FROM 'true' OR program->>'currency' IS DISTINCT FROM 'YER'
 OR (program->>'eligibleMinorPerUnit')::bigint>(SELECT price_minor*2 FROM catalog.store_items WHERE id=item)
 THEN RAISE EXCEPTION 'Synthetic Store loyalty program must be active and cover the sample purchase'; END IF;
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
 SELECT promotions.public_discount_quote(shop,i.price_minor*2,i.currency) INTO STRICT discount_quote FROM catalog.store_items i WHERE i.id=item;
 IF commerce.save_checkout_attempt(customer,'00000000-0000-4000-8000-00000000d0b0',
   jsonb_build_object('requestId','00000000-0000-4000-8000-00000000d0b0','storeId',shop,
    'deliveryThresholdReview',jsonb_build_object('version',policy->'version','platformVersion',policy->'platformVersion'),
    'automaticDiscountReview',jsonb_strip_nulls(jsonb_build_object('campaignId',discount_quote#>'{discount,campaignId}',
     'code',discount_quote#>'{discount,code}','discountMinor',coalesce(discount_quote#>'{discount,discountMinor}','0'::jsonb)))))<>1
 THEN RAISE EXCEPTION 'Synthetic custody checkout review failed'; END IF;
 -- Fund the synthetic Customer through the normal reconciliation owner.
 PERFORM pg_advisory_xact_lock(hashtextextended(
  'finance:synthetic:synthetic-a:00000000-0000-4000-8000-00000000d0b4',0));
 PERFORM id FROM identity.people WHERE id=7101 FOR UPDATE;
 -- Preserve the original transfer binding on replay, including retired wallets.
 SELECT wallet_ref INTO wallet FROM finance.synthetic_topups
 WHERE provider='synthetic-a' AND transfer_ref='00000000-0000-4000-8000-00000000d0b4' AND person_id=7101;
 IF wallet IS NULL THEN
  SELECT wallet_ref INTO wallet FROM finance.synthetic_wallet_versions
  WHERE role='customer' AND person_id=7101 AND provider='synthetic-a' ORDER BY version DESC LIMIT 1;
 END IF;
 IF wallet IS NULL THEN
  SELECT wallet_ref INTO wallet FROM finance.synthetic_wallet_bindings
  WHERE role='customer' AND person_id=7101 AND provider='synthetic-a' ORDER BY wallet_ref LIMIT 1;
 END IF;
 IF wallet IS NULL THEN
  wallet:='00000000-0000-4000-8000-00000000d0b3';
  INSERT INTO finance.synthetic_wallet_bindings(provider,wallet_ref,role,person_id,merchant_id)
  VALUES ('synthetic-a',wallet,'customer',7101,NULL) ON CONFLICT DO NOTHING;
 END IF;
 receipt:=finance.reconcile_synthetic_topup(operator_subject,'synthetic-a',
  '00000000-0000-4000-8000-00000000d0b4',wallet,
  'confirmed','YER',100000,0,100000);
 IF receipt->>'status' IS DISTINCT FROM 'confirmed' THEN RAISE EXCEPTION 'Synthetic topup failed'; END IF;
 purchase:=commerce.create_order_with_pin(customer,shop,'00000000-0000-4000-8000-00000000d0b0',
  ARRAY[item],ARRAY[2],'delivery',area,'شارع إرجاع تجريبي','مستلم تجريبي','bthwani',
  NULL,NULL,discount_quote#>>'{discount,code}','wallet',false,NULL,NULL);
 IF purchase<=0 THEN RAISE EXCEPTION 'Synthetic custody checkout failed %',purchase; END IF;
 PERFORM commerce.close_checkout_attempt(customer,'00000000-0000-4000-8000-00000000d0b0');
 SELECT total_minor INTO STRICT amount FROM commerce.orders WHERE id=purchase;
 IF finance.hold_order_payment_fenced(customer,purchase,'00000000-0000-4000-8000-00000000d0b1',1,amount,'YER')<=0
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
 IF rev<1 THEN RAISE EXCEPTION 'Synthetic delivery receipt failed'; END IF;
 rev:=finance.settle_order_by_policy(operator_subject,purchase);
 IF rev<=0 OR NOT finance.has_verified_order_payment(purchase)
 OR NOT EXISTS(SELECT FROM promotions.completed_loyalty_earnings WHERE order_id=purchase AND outcome='earned' AND points>0)
 THEN RAISE EXCEPTION 'Synthetic loyalty settlement or earning failed for order %',purchase; END IF;
END;
$$;
