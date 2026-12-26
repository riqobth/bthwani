\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
\if :{?marketing_sources}
SET LOCAL bthwani.marketing_sources='on';
\endif
\if :{?coupon_refund_concurrency}
SET LOCAL bthwani.coupon_refund_setup='on';
\endif
INSERT INTO identity.people(id) VALUES (19998001),(19998002),(19998003),(19998004);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('19998001-0000-4000-8000-000000000001',19998001),
 ('19998002-0000-4000-8000-000000000001',19998002),
 ('19998003-0000-4000-8000-000000000001',19998003),
 ('19998004-0000-4000-8000-000000000001',19998004);
INSERT INTO operators.operators(id,person_id,state) VALUES
 (19998001,19998001,'active'),(19998004,19998004,'active');
INSERT INTO finance.synthetic_refund_approvers(person_id) VALUES (19998001);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (19998002,19998002,'active'),(19998004,19998004,'active');
INSERT INTO merchants.stores(id,name) VALUES (19998005,'Unrelated coupon store');
INSERT INTO promotions.coupons(store_id,code,title,discount_type,discount_value,currency)
 VALUES (19998005,'FOREIGN202','Other Store coupon','fixed_minor',202,'YER');
DO $$
DECLARE
 op uuid:='19998001-0000-4000-8000-000000000001';
 merchant uuid:='19998002-0000-4000-8000-000000000001';
 customer uuid:='19998003-0000-4000-8000-000000000001';
 store bigint; item bigint; other_item bigint; o bigint; partial_order bigint; multi_order bigint;
 percent_order bigint; zero_discount_order bigint; free_order bigint; loop_order bigint;
 report jsonb; campaign bigint; coupon bigint; intent jsonb; intent_id uuid;
 version text; preview jsonb; receipt jsonb; account bigint; other_account bigint; balance bigint; entry bigint; snapshot jsonb;
BEGIN
 store:=merchants.create_draft(merchant,gen_random_uuid(),'Coupon refund store');
 ASSERT merchants.save_categorized_draft(merchant,store,1,'Coupon refund store','Aden','Street',(SELECT (category_entry.value->>'id')::bigint FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) AS category_entry(value) WHERE category_entry.value->>'nameAr'='البقالات والسوبر ماركت'),'submitted')=2;
 ASSERT merchants.review_submission(op,store,2,'publish','')=3;
 item:=catalog.create_item(merchant,store,gen_random_uuid(),'First','unit',1001,'YER',20,true);
 other_item:=catalog.create_item(merchant,store,gen_random_uuid(),'Second','unit',503,'YER',20,true);
 ASSERT promotions.create_store_coupon(merchant,store,'REFUND202','Synthetic discount','fixed_minor',202,'YER',0,NULL,true,NULL,NULL) IS NOT NULL;
 SELECT id INTO coupon FROM promotions.coupons WHERE store_id=store AND code='REFUND202';
 BEGIN
   PERFORM promotions.create_campaign(merchant,store,coupon,'Past',now()-interval '2 days',now()-interval '1 day',true);
   ASSERT false;
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 campaign:=(promotions.create_campaign(merchant,store,coupon,'Test',now()-interval '1 day',now()+interval '1 day',false)->>'id')::bigint;
 ASSERT campaign IS NOT NULL;
 ASSERT promotions.campaign_results(customer,store,7) IS NULL;
 ASSERT promotions.operator_campaign_results(merchant,7) IS NULL;
 ASSERT NOT has_function_privilege('scope_runtime','promotions.campaign_results_data(bigint,integer)','EXECUTE');
 INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
 VALUES('29810000-0000-4000-8000-000000000001',store,'YER',500,'order_total','platform','wallet','truncate_minor',
   tstzrange(now()-interval '1 hour',now()+interval '1 hour','[)'),'synthetic_preview');
 INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref)
 VALUES('29810000-0000-4000-8000-000000000001',19998002,gen_random_uuid());
 INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
 VALUES('29810000-0000-4000-8000-000000000001',19998002,19998001,gen_random_uuid());
 INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
 SELECT id,store_id,currency,effective,19998001,gen_random_uuid() FROM finance.store_agreement_versions
 WHERE id='29810000-0000-4000-8000-000000000001';
 ASSERT finance.credit_customer_wallet(op,19998003,gen_random_uuid(),20000,'YER')>0;
 o:=commerce.create_order_with_saved_address(customer,store,'19998000-0000-4000-8000-000000000011',ARRAY[item],ARRAY[2],
   'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'REFUND202','wallet',false,NULL,NULL,NULL);
 partial_order:=commerce.create_order_with_saved_address(customer,store,gen_random_uuid(),ARRAY[item],ARRAY[2],
   'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'REFUND202','wallet',false,NULL,NULL,NULL);
 multi_order:=commerce.create_order_with_saved_address(customer,store,gen_random_uuid(),ARRAY[item,other_item],ARRAY[2,1],
   'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'REFUND202','wallet',false,NULL,NULL,NULL);
 PERFORM promotions.create_store_coupon(merchant,store,'PERCENT33','Synthetic percentage','percent_bps',3333,NULL,0,NULL,true,NULL,NULL);
 PERFORM promotions.create_store_coupon(merchant,store,'TINY','Synthetic small discount','percent_bps',1,NULL,0,NULL,true,NULL,NULL);
 PERFORM promotions.create_store_coupon(merchant,store,'FREE','Synthetic full discount','percent_bps',10000,NULL,0,NULL,true,NULL,NULL);
 percent_order:=commerce.create_order_with_saved_address(customer,store,'19998000-0000-4000-8000-000000000012',ARRAY[item],ARRAY[2],
   'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'PERCENT33','wallet',false,NULL,NULL,NULL);
 zero_discount_order:=commerce.create_order_with_saved_address(customer,store,gen_random_uuid(),ARRAY[item],ARRAY[1],
   'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'TINY','wallet',false,NULL,NULL,NULL);
 free_order:=commerce.create_order_with_saved_address(customer,store,gen_random_uuid(),ARRAY[item],ARRAY[1],
   'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'FREE','wallet',false,NULL,NULL,NULL);
 ASSERT o>0 AND partial_order>0 AND multi_order>0 AND percent_order>0 AND zero_discount_order>0 AND free_order>0;
 ASSERT (SELECT total_minor FROM commerce.orders WHERE id=o)=1800;
 ASSERT (SELECT subtotal_minor=2002 AND discount_minor=202 AND final_total_minor=1800
   AND funding_source='merchant' FROM promotions.order_redemptions WHERE order_id=o);
 ASSERT (SELECT subtotal_minor=2002 AND discount_minor=667 AND final_total_minor=1335
   FROM promotions.order_redemptions WHERE order_id=percent_order);
 ASSERT (SELECT discount_minor=0 AND final_total_minor=1001 FROM promotions.order_redemptions WHERE order_id=zero_discount_order);
 ASSERT (SELECT discount_minor=1001 AND final_total_minor=0 FROM promotions.order_redemptions WHERE order_id=free_order);
 ASSERT finance.hold_order_payment(customer,o,gen_random_uuid())>0;
 ASSERT finance.hold_order_payment(customer,partial_order,gen_random_uuid())>0;
 ASSERT finance.hold_order_payment(customer,multi_order,gen_random_uuid())>0;
 ASSERT finance.hold_order_payment(customer,percent_order,gen_random_uuid())>0;
 ASSERT finance.hold_order_payment(customer,zero_discount_order,gen_random_uuid())>0;
 ASSERT promotions.campaign_results(merchant,store,7)->'rows'='[]'::jsonb;
 UPDATE commerce.orders SET status='completed' WHERE id IN(o,partial_order,multi_order,percent_order,zero_discount_order,free_order);
 report:=promotions.campaign_results(merchant,store,7)->'rows'->0;
 ASSERT report->>'completedOrders'='3' AND report->>'settledOrders'='0' AND report->>'settledMinor'='0';
 ASSERT finance.settle_order_by_policy(op,o)>0;
 ASSERT finance.settle_order_by_policy(op,partial_order)>0;
 ASSERT finance.settle_order_by_policy(op,multi_order)>0;
 ASSERT finance.settle_order_by_policy(op,percent_order)>0;
 ASSERT finance.settle_order_by_policy(op,zero_discount_order)>0;
 PERFORM commerce.request_after_delivery_review(customer,o,'damaged_item');
 PERFORM commerce.ack_after_delivery_review(merchant,store,o);
 PERFORM commerce.record_return_inspection(merchant,store,o,item,'receive',2,NULL);
 PERFORM commerce.record_return_inspection(merchant,store,o,item,'inspect',NULL,'apparently_intact');
 PERFORM finance.attest_return_coupon_evidence(op,o,item,finance.return_evidence_version(finance.return_evidence_snapshot(o,item)),true);
 PERFORM commerce.request_after_delivery_review(customer,partial_order,'damaged_item');
 PERFORM commerce.ack_after_delivery_review(merchant,store,partial_order);
 PERFORM commerce.record_return_inspection(merchant,store,partial_order,item,'receive',1,NULL);
 PERFORM commerce.record_return_inspection(merchant,store,partial_order,item,'inspect',NULL,'apparently_intact');
 PERFORM finance.attest_return_coupon_evidence(op,partial_order,item,
   finance.return_evidence_version(finance.return_evidence_snapshot(partial_order,item)),true);
 PERFORM commerce.request_after_delivery_review(customer,multi_order,'damaged_item');
 PERFORM commerce.ack_after_delivery_review(merchant,store,multi_order);
 PERFORM commerce.record_return_inspection(merchant,store,multi_order,item,'receive',2,NULL);
 PERFORM commerce.record_return_inspection(merchant,store,multi_order,other_item,'receive',1,NULL);
 PERFORM commerce.record_return_inspection(merchant,store,multi_order,item,'inspect',NULL,'apparently_intact');
 PERFORM commerce.record_return_inspection(merchant,store,multi_order,other_item,'inspect',NULL,'apparently_intact');
 PERFORM finance.attest_return_coupon_evidence(op,multi_order,item,
   finance.return_evidence_version(finance.return_evidence_snapshot(multi_order,item)),true);
 PERFORM finance.attest_return_coupon_evidence(op,multi_order,other_item,
   finance.return_evidence_version(finance.return_evidence_snapshot(multi_order,other_item)),true);
 FOREACH loop_order IN ARRAY ARRAY[percent_order,zero_discount_order,free_order] LOOP
   PERFORM commerce.request_after_delivery_review(customer,loop_order,'damaged_item');
   PERFORM commerce.ack_after_delivery_review(merchant,store,loop_order);
   PERFORM commerce.record_return_inspection(merchant,store,loop_order,item,'receive',
     CASE WHEN loop_order=percent_order THEN 2 ELSE 1 END,NULL);
   PERFORM commerce.record_return_inspection(merchant,store,loop_order,item,'inspect',NULL,'apparently_intact');
   PERFORM finance.attest_return_coupon_evidence(op,loop_order,item,
     finance.return_evidence_version(finance.return_evidence_snapshot(loop_order,item)),true);
 END LOOP;
 IF current_setting('bthwani.coupon_refund_setup',true)='on' THEN RETURN; END IF;
 preview:=finance.read_inspected_wallet_refund(op,percent_order,item);
 ASSERT preview->>'status'='eligible' AND (preview->>'amountMinor')::bigint=1335
   AND (preview->>'merchantMinor')::bigint=1269 AND (preview->>'platformMinor')::bigint=66;
 ASSERT finance.read_inspected_wallet_refund(op,zero_discount_order,item)->>'amountMinor'='1001';
 ASSERT finance.read_inspected_wallet_refund(op,free_order,item)='409'::jsonb,
   'a fully discounted order has no paid amount to refund';
 -- A rounded-zero redemption still carries identity, release and approval evidence.
 snapshot:=finance.read_inspected_wallet_refund(op,zero_discount_order,item);
 ASSERT snapshot->>'status'='eligible';
 UPDATE promotions.order_redemptions SET released_at=clock_timestamp() WHERE order_id=zero_discount_order;
 ASSERT finance.read_inspected_wallet_refund(op,zero_discount_order,item)='409'::jsonb;
 UPDATE promotions.order_redemptions SET released_at=NULL WHERE order_id=zero_discount_order;
 UPDATE promotions.order_redemptions SET coupon_id=(
   SELECT id FROM promotions.coupons WHERE store_id=19998005 AND code='FOREIGN202') WHERE order_id=zero_discount_order;
 ASSERT finance.read_inspected_wallet_refund(op,zero_discount_order,item)='409'::jsonb;
 UPDATE promotions.order_redemptions SET coupon_id=(
   SELECT id FROM promotions.coupons WHERE store_id=store AND code='PERCENT33') WHERE order_id=zero_discount_order;
 ASSERT finance.read_inspected_wallet_refund(op,zero_discount_order,item)='409'::jsonb;
 UPDATE promotions.order_redemptions SET coupon_id=(
   SELECT id FROM promotions.coupons WHERE store_id=store AND code='TINY') WHERE order_id=zero_discount_order;
 UPDATE promotions.order_redemptions SET code='PERCENT33' WHERE order_id=zero_discount_order;
 ASSERT finance.read_inspected_wallet_refund(op,zero_discount_order,item)='409'::jsonb;
 UPDATE promotions.order_redemptions SET code='TINY',redeemed_at=redeemed_at+interval '1 microsecond'
   WHERE order_id=zero_discount_order;
 ASSERT finance.refund_inspected_wallet_order(op,zero_discount_order,item,gen_random_uuid(),
   snapshot->>'evidenceVersion','full_return_verified')='409'::jsonb;
 UPDATE promotions.order_redemptions SET redeemed_at=redeemed_at-interval '1 microsecond' WHERE order_id=zero_discount_order;
 -- Later coupon expiry and deactivation do not alter the captured purchase.
 PERFORM promotions.set_store_coupon_active(merchant,store,
   (SELECT coupon_id FROM promotions.order_redemptions WHERE order_id=o),
   (SELECT c.revision FROM promotions.coupons c JOIN promotions.order_redemptions r ON r.coupon_id=c.id WHERE r.order_id=o),false);
 UPDATE promotions.coupons SET expires_at=clock_timestamp()-interval '1 second'
   WHERE id=(SELECT coupon_id FROM promotions.order_redemptions WHERE order_id=o);
 ASSERT finance.read_partial_inspected_wallet_refund(op,partial_order,item)='409'::jsonb;
 ASSERT finance.read_inspected_wallet_refund(op,multi_order,item)='409'::jsonb;
 ASSERT finance.read_partial_inspected_wallet_refund(op,multi_order,item)='409'::jsonb;
 ASSERT finance.read_inspected_wallet_refund('19998004-0000-4000-8000-000000000001',o,item)='403'::jsonb;
 preview:=finance.read_inspected_wallet_refund(op,o,item);
 ASSERT preview->>'status'='eligible' AND (preview->>'amountMinor')::bigint=1800
   AND (preview->>'merchantMinor')::bigint=1710 AND (preview->>'platformMinor')::bigint=90,
   'fully returned discounted order must use net paid and actual settlement shares';
 version:=preview->>'evidenceVersion';
 -- A changed captured coupon must invalidate the original approval.
 UPDATE promotions.order_redemptions SET code='CHANGED202' WHERE order_id=o;
 ASSERT finance.refund_inspected_wallet_order(op,o,item,gen_random_uuid(),version,'full_return_verified')='409'::jsonb;
 UPDATE promotions.order_redemptions SET code='REFUND202' WHERE order_id=o;
 UPDATE promotions.order_redemptions SET title='Changed captured title' WHERE order_id=o;
 ASSERT finance.read_inspected_wallet_refund(op,o,item)='409'::jsonb,
   'a changed captured coupon title requires a new evidence attestation';
 ASSERT finance.refund_inspected_wallet_order(op,o,item,gen_random_uuid(),version,'full_return_verified')='409'::jsonb,
   'a changed captured coupon title invalidates approval';
 UPDATE promotions.order_redemptions SET title='Synthetic discount' WHERE order_id=o;
 UPDATE promotions.order_redemptions SET coupon_id=(
   SELECT id FROM promotions.coupons WHERE store_id=store AND code='PERCENT33') WHERE order_id=o;
 ASSERT finance.read_inspected_wallet_refund(op,o,item)='409'::jsonb,
   'a different coupon from the same Store must match the captured code';
 -- Preserve the same Store and code while simulating a replaced coupon ID.
 -- The original approval must still bind the captured coupon identity.
 UPDATE promotions.coupons SET code='REFUNDOLD' WHERE store_id=store AND code='REFUND202';
 UPDATE promotions.coupons SET code='REFUND202' WHERE store_id=store AND code='PERCENT33';
 UPDATE promotions.order_redemptions SET coupon_id=(
   SELECT id FROM promotions.coupons WHERE store_id=store AND code='REFUND202') WHERE order_id=o;
 ASSERT finance.refund_inspected_wallet_order(op,o,item,gen_random_uuid(),version,'full_return_verified')='409'::jsonb,
   'a different captured coupon identity invalidates approval';
 UPDATE promotions.order_redemptions SET coupon_id=(
   SELECT id FROM promotions.coupons WHERE store_id=store AND code='REFUNDOLD') WHERE order_id=o;
 UPDATE promotions.coupons SET code='PERCENT33' WHERE store_id=store AND code='REFUND202';
 UPDATE promotions.coupons SET code='REFUND202' WHERE store_id=store AND code='REFUNDOLD';
 UPDATE promotions.order_redemptions SET coupon_id=(
   SELECT id FROM promotions.coupons WHERE store_id=19998005 AND code='FOREIGN202') WHERE order_id=o;
 ASSERT finance.read_inspected_wallet_refund(op,o,item)='409'::jsonb,
   'a foreign coupon identity is ineligible even for a fresh preview';
 UPDATE promotions.order_redemptions SET coupon_id=(
   SELECT id FROM promotions.coupons WHERE store_id=store AND code='REFUND202') WHERE order_id=o;
 UPDATE promotions.order_redemptions SET store_id=19998005 WHERE order_id=o;
 ASSERT finance.read_inspected_wallet_refund(op,o,item)='409'::jsonb,
   'a coupon from another Store is ineligible';
 UPDATE promotions.order_redemptions SET store_id=store WHERE order_id=o;
 UPDATE promotions.coupons SET store_id=19998005
   WHERE id=(SELECT coupon_id FROM promotions.order_redemptions WHERE order_id=o);
 ASSERT finance.read_inspected_wallet_refund(op,o,item)='409'::jsonb,
   'the referenced coupon must belong to the captured Store';
 UPDATE promotions.coupons SET store_id=store
   WHERE id=(SELECT coupon_id FROM promotions.order_redemptions WHERE order_id=o);
 UPDATE promotions.order_redemptions SET discount_value=201 WHERE order_id=o;
 ASSERT finance.read_inspected_wallet_refund(op,o,item)='409'::jsonb,
   'the captured discount must match its original calculation';
 UPDATE promotions.order_redemptions SET discount_value=202 WHERE order_id=o;
 UPDATE promotions.order_redemptions SET released_at=clock_timestamp() WHERE order_id=o;
 ASSERT finance.read_inspected_wallet_refund(op,o,item)='409'::jsonb;
 UPDATE promotions.order_redemptions SET released_at=NULL WHERE order_id=o;
 UPDATE finance.postings SET amount_minor=amount_minor+1
   WHERE entry_id=(preview->>'holdEntryId')::bigint AND amount_minor=1800;
 ASSERT finance.read_inspected_wallet_refund(op,o,item)='409'::jsonb,
   'the original hold postings must match the exact paid amount';
 UPDATE finance.postings SET amount_minor=amount_minor-1
   WHERE entry_id=(preview->>'holdEntryId')::bigint AND amount_minor=1801;
 SELECT a.id,a.balance_minor INTO account,balance FROM finance.accounts a
   JOIN finance.postings p ON p.account_id=a.id
   WHERE p.entry_id=(preview->>'settlementEntryId')::bigint AND a.owner_type='merchant';
 other_account:=finance.ensure_account('merchant',19998004,'available','YER');
 UPDATE finance.accounts SET balance_minor=1710 WHERE id=other_account;
 UPDATE finance.postings SET account_id=other_account
   WHERE entry_id=(preview->>'settlementEntryId')::bigint AND account_id=account;
 ASSERT finance.read_inspected_wallet_refund(op,o,item)='409'::jsonb,
   'a settlement credited to another Merchant cannot be refunded';
 ASSERT finance.refund_inspected_wallet_order(op,o,item,gen_random_uuid(),version,'full_return_verified')='409'::jsonb;
 UPDATE finance.postings SET account_id=account
   WHERE entry_id=(preview->>'settlementEntryId')::bigint AND account_id=other_account;
 UPDATE finance.accounts SET balance_minor=0 WHERE id=other_account;
 UPDATE finance.accounts SET balance_minor=0 WHERE id=account;
 ASSERT finance.refund_inspected_wallet_order(op,o,item,gen_random_uuid(),version,'full_return_verified')='409'::jsonb;
 UPDATE finance.accounts SET balance_minor=balance WHERE id=account;
 receipt:=finance.refund_inspected_wallet_order(op,o,item,'19998000-0000-4000-8000-000000000001',version,'full_return_verified');
 ASSERT receipt->>'status'='recorded' AND (receipt->>'amountMinor')::bigint=1800;
 ASSERT finance.refund_inspected_wallet_order(op,o,item,'19998000-0000-4000-8000-000000000001',version,'full_return_verified')=receipt;
 ASSERT finance.refund_inspected_wallet_order(op,o,item,gen_random_uuid(),version,'full_return_verified')='409'::jsonb;
 ASSERT finance.refund_partial_inspected_wallet_order(op,o,item,gen_random_uuid(),version,'partial_return_verified')='409'::jsonb;
 entry:=(receipt->>'refundEntryId')::bigint;
 ASSERT (SELECT sum(amount_minor) FROM finance.postings WHERE entry_id=entry)=0;
 ASSERT (SELECT balance_minor FROM finance.accounts WHERE id=account)=balance-1710;
 ASSERT (SELECT count(*) FROM finance.journal_entries WHERE reference_type='order_refund' AND reference_id=o)=1;
 report:=promotions.campaign_results(merchant,store,30)->'rows'->0;
 ASSERT report @> '{"currency":"YER","completedOrders":3,"salesMinor":5903,"discountMinor":606,
   "settledOrders":3,"settledMinor":5903,"refundedOrders":1,"refundMinor":1800}'::jsonb,report::text;
 ASSERT EXISTS (SELECT FROM jsonb_array_elements(promotions.operator_campaign_results(op,30)->'rows') v
   WHERE (v->>'campaignId')::bigint=campaign AND v-'platformRevenueMinor'=report-'platformRevenueMinor');
 IF current_setting('bthwani.marketing_sources',true)='on' THEN
  INSERT INTO commerce.checkout_attempts(request_id,customer_person_id,reviewed_body,closed)
  SELECT request_id,customer_person_id,jsonb_build_object('requestId',request_id,'storeId',store_id,'campaignId',campaign),true
  FROM commerce.orders WHERE id IN(o,percent_order);
  -- A foreign or nonexistent campaign cannot contribute to a report.
  INSERT INTO commerce.checkout_attempts(request_id,customer_person_id,reviewed_body,closed)
  SELECT request_id,customer_person_id,jsonb_build_object('requestId',request_id,'storeId',store_id,'campaignId',9007199254740991),true
  FROM commerce.orders WHERE id=multi_order;
  report:=promotions.campaign_results(merchant,store,30)->'rows'->0;
  ASSERT report @> '{"linkedOrders":2,"returningCustomers":1,"platformRevenueMinor":null}'::jsonb,report::text;
  ASSERT EXISTS (SELECT FROM jsonb_array_elements(promotions.operator_campaign_results(op,30)->'rows') v
   WHERE (v->>'campaignId')::bigint=campaign AND (v->>'platformRevenueMinor')::bigint=205),
   'operator revenue must match posted commission less the refund';
  intent_id:=gen_random_uuid();
  intent:=jsonb_build_object('requestId',intent_id,'storeId',store,'campaignId',campaign);
  ASSERT commerce.guard_checkout_attempt(customer,intent_id,intent)=-1;
  ASSERT commerce.save_checkout_attempt(customer,intent_id,intent)=1;
  ASSERT commerce.guard_checkout_attempt(customer,intent_id,intent)=1;
  ASSERT commerce.guard_checkout_attempt(customer,intent_id,intent-'campaignId')=-1;
 END IF;
 ASSERT finance.customer_inspected_wallet_refund(customer,o,item)->>'amountMinor'='1800';
 ASSERT finance.merchant_inspected_wallet_refund(merchant,o,item)=finance.customer_inspected_wallet_refund(customer,o,item);
 ASSERT finance.customer_inspected_wallet_refund(merchant,o,item)='404'::jsonb;
 ASSERT finance.merchant_inspected_wallet_refund(customer,o,item)='404'::jsonb;
 ASSERT (SELECT released_at IS NULL FROM promotions.order_redemptions WHERE order_id=o),
   'a refund does not restore coupon usage';
 receipt:=finance.refund_inspected_wallet_order(op,zero_discount_order,item,gen_random_uuid(),
   snapshot->>'evidenceVersion','full_return_verified');
 ASSERT receipt->>'status'='recorded' AND (receipt->>'amountMinor')::bigint=1001;
END;
$$;
\if :{?coupon_refund_concurrency}
COMMIT;
\else
ROLLBACK;
\endif
