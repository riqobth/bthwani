\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (29997001),(29997002),(29997003);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('29997001-0000-4000-8000-000000000001',29997001),
 ('29997002-0000-4000-8000-000000000001',29997002),
 ('29997003-0000-4000-8000-000000000001',29997003);
INSERT INTO operators.operators(id,person_id,state) VALUES (29997001,29997001,'active');
INSERT INTO finance.synthetic_refund_approvers(person_id) VALUES (29997001);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (29997002,29997002,'active');
INSERT INTO merchants.stores(id,name) VALUES (29997005,'Foreign coupon evidence store');
DO $$
DECLARE
 op uuid:='29997001-0000-4000-8000-000000000001';
 merchant uuid:='29997002-0000-4000-8000-000000000001';
 customer uuid:='29997003-0000-4000-8000-000000000001';
 store bigint; item bigint; other_item bigint; discounted bigint; zero_order bigint; plain bigint;
 snapshot jsonb; old_snapshot jsonb; page jsonb; detail jsonb; attestation jsonb; version text; old_version text;
BEGIN
 store:=merchants.create_draft(merchant,gen_random_uuid(),'Coupon evidence store');
 ASSERT merchants.save_categorized_draft(merchant,store,1,'Coupon evidence store','Aden','Street',(SELECT (category_entry.value->>'id')::bigint FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) AS category_entry(value) WHERE category_entry.value->>'nameAr'='البقالات والسوبر ماركت'),'submitted')=2;
 ASSERT merchants.review_submission(op,store,2,'publish','')=3;
 item:=catalog.create_item(merchant,store,gen_random_uuid(),'First','unit',500,'YER',20,true);
 other_item:=catalog.create_item(merchant,store,gen_random_uuid(),'Second','unit',100,'YER',20,true);
 PERFORM promotions.create_store_coupon(merchant,store,'SAVE300','Merchant offer','fixed_minor',300,'YER',0,NULL,true,NULL,NULL);
 PERFORM promotions.create_store_coupon(merchant,store,'TINY','Tiny offer','percent_bps',1,NULL,0,NULL,true,NULL,NULL);
 INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
 VALUES('29710000-0000-4000-8000-000000000001',store,'YER',500,'order_total','platform','wallet','truncate_minor',
  tstzrange(now()-interval '1 hour',now()+interval '1 hour','[)'),'synthetic_preview');
 INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref)
 VALUES('29710000-0000-4000-8000-000000000001',29997002,gen_random_uuid());
 INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
 VALUES('29710000-0000-4000-8000-000000000001',29997002,29997001,gen_random_uuid());
 INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
 SELECT id,store_id,currency,effective,29997001,gen_random_uuid() FROM finance.store_agreement_versions
 WHERE id='29710000-0000-4000-8000-000000000001';
 ASSERT finance.credit_customer_wallet(op,29997003,gen_random_uuid(),10000,'YER')>0;
 discounted:=commerce.create_order_with_saved_address(customer,store,gen_random_uuid(),ARRAY[item,other_item],ARRAY[2,1],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'SAVE300','wallet',false,NULL,NULL,NULL);
 zero_order:=commerce.create_order_with_saved_address(customer,store,gen_random_uuid(),ARRAY[item],ARRAY[2],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'TINY','wallet',false,NULL,NULL,NULL);
 plain:=commerce.create_order_with_saved_address(customer,store,gen_random_uuid(),ARRAY[item],ARRAY[1],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false,NULL,NULL,NULL);
 ASSERT finance.hold_order_payment(customer,discounted,gen_random_uuid())>0;
 ASSERT finance.hold_order_payment(customer,zero_order,gen_random_uuid())>0;
 ASSERT finance.hold_order_payment(customer,plain,gen_random_uuid())>0;
 UPDATE commerce.orders SET status='completed' WHERE id IN(discounted,zero_order,plain);
 ASSERT finance.settle_order_by_policy(op,discounted)>0;
 ASSERT finance.settle_order_by_policy(op,zero_order)>0;
 ASSERT finance.settle_order_by_policy(op,plain)>0;
 PERFORM commerce.request_after_delivery_review(customer,discounted,'damaged_item');
 PERFORM commerce.ack_after_delivery_review(merchant,store,discounted);
 PERFORM commerce.record_return_inspection(merchant,store,discounted,item,'receive',2,NULL);
 PERFORM commerce.record_return_inspection(merchant,store,discounted,other_item,'receive',1,NULL);
 PERFORM commerce.record_return_inspection(merchant,store,discounted,item,'inspect',NULL,'apparently_intact');
 PERFORM commerce.record_return_inspection(merchant,store,discounted,other_item,'inspect',NULL,'apparently_intact');
 PERFORM commerce.request_after_delivery_review(customer,zero_order,'damaged_item');
 PERFORM commerce.ack_after_delivery_review(merchant,store,zero_order);
 PERFORM commerce.record_return_inspection(merchant,store,zero_order,item,'receive',1,NULL);
 PERFORM commerce.record_return_inspection(merchant,store,zero_order,item,'inspect',NULL,'apparently_intact');
 PERFORM commerce.request_after_delivery_review(customer,plain,'damaged_item');
 PERFORM commerce.ack_after_delivery_review(merchant,store,plain);
 PERFORM commerce.record_return_inspection(merchant,store,plain,item,'receive',1,NULL);
 PERFORM commerce.record_return_inspection(merchant,store,plain,item,'inspect',NULL,'apparently_intact');

 snapshot:=finance.return_evidence_snapshot(discounted,item);
 ASSERT snapshot ? 'coupon' AND snapshot ? 'lines' AND jsonb_array_length(snapshot->'lines')=2;
 old_snapshot:=snapshot-'coupon'-'lines';
 old_version:=finance.return_evidence_version(old_snapshot);
 INSERT INTO finance.return_evidence_attestations(order_id,item_id,evidence_version,snapshot,attested_by)
 VALUES(discounted,item,old_version,old_snapshot,29997001);
 version:=finance.return_evidence_version(snapshot);
 ASSERT version<>old_version;
 page:=finance.read_return_payment_evidence_with_coupons(op,NULL,NULL,true);
 SELECT value INTO detail FROM jsonb_array_elements(page->'items') WHERE (value->>'orderId')::bigint=discounted
   AND (value->>'itemId')::bigint=item;
 ASSERT page->>'couponEvidenceIncluded'='true' AND detail->'attestation'->>'state'='changed';
 ASSERT (detail->>'lineTotalMinor')::bigint=1000 AND (detail->>'orderTotalMinor')::bigint=800;
 ASSERT detail->'coupon'->>'code'='SAVE300' AND (detail->'coupon'->>'lineCount')::int=2
   AND jsonb_array_length(detail->'coupon'->'lines')=2;
 ASSERT finance.attest_return_evidence(op,discounted,item,version)='409'::jsonb,
   'Legacy clients cannot attest a coupon even when they know the current hash';
 ASSERT finance.attest_return_coupon_evidence(op,discounted,item,old_version,true)='409'::jsonb;
 ASSERT finance.attest_return_coupon_evidence(op,discounted,item,version,false)='409'::jsonb;
 attestation:=finance.attest_return_coupon_evidence(op,discounted,item,version,true);
 ASSERT attestation->>'state'='recorded';
 UPDATE promotions.order_redemptions SET title='Changed offer' WHERE order_id=discounted;
 ASSERT finance.return_evidence_version(finance.return_evidence_snapshot(discounted,item))<>version;
 ASSERT finance.attest_return_coupon_evidence(op,discounted,item,version,true)='409'::jsonb;
 page:=finance.read_return_payment_evidence_with_coupons(op,NULL,NULL,true);
 SELECT value INTO detail FROM jsonb_array_elements(page->'items') WHERE (value->>'orderId')::bigint=discounted
   AND (value->>'itemId')::bigint=item;
 ASSERT detail->'attestation'->>'state'='changed' AND detail->'coupon'->>'title'='Changed offer';
 UPDATE promotions.order_redemptions SET title='Merchant offer' WHERE order_id=discounted;
 UPDATE commerce.order_items SET title='Changed other line' WHERE order_id=discounted AND item_id=other_item;
 ASSERT finance.return_evidence_version(finance.return_evidence_snapshot(discounted,item))<>version,
   'The attestation binds every captured line';
 ASSERT finance.attest_return_coupon_evidence(op,discounted,item,version,true)='409'::jsonb;
 UPDATE commerce.order_items SET title='Second' WHERE order_id=discounted AND item_id=other_item;
 ASSERT finance.return_evidence_version(finance.return_evidence_snapshot(discounted,item))=version;
 UPDATE promotions.order_redemptions SET store_id=29997005 WHERE order_id=discounted;
 BEGIN
  PERFORM finance.return_evidence_snapshot(discounted,item);
  RAISE EXCEPTION 'Cross-store coupon accepted';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
 UPDATE promotions.order_redemptions SET store_id=store WHERE order_id=discounted;
 UPDATE promotions.order_redemptions SET discount_value=301 WHERE order_id=discounted;
 BEGIN
  PERFORM finance.return_evidence_snapshot(discounted,item);
  RAISE EXCEPTION 'Conflicting coupon arithmetic accepted';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
 UPDATE promotions.order_redemptions SET discount_value=300 WHERE order_id=discounted;
 UPDATE promotions.order_redemptions SET code='OTHERCODE' WHERE order_id=discounted;
 BEGIN
  PERFORM finance.return_evidence_snapshot(discounted,item);
  RAISE EXCEPTION 'Mismatched coupon identity accepted';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
 UPDATE promotions.order_redemptions SET code='SAVE300',currency='USD' WHERE order_id=discounted;
 BEGIN
  PERFORM finance.return_evidence_snapshot(discounted,item);
  RAISE EXCEPTION 'Mismatched coupon currency accepted';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
 UPDATE promotions.order_redemptions SET currency='YER' WHERE order_id=discounted;
 UPDATE promotions.order_redemptions SET released_at=clock_timestamp() WHERE order_id=discounted;
 BEGIN
  PERFORM finance.return_evidence_snapshot(discounted,item);
  RAISE EXCEPTION 'Released coupon accepted';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
 UPDATE promotions.order_redemptions SET released_at=NULL WHERE order_id=discounted;
 UPDATE commerce.order_items SET unit_price_minor=501 WHERE order_id=discounted AND item_id=item;
 BEGIN
  PERFORM finance.return_evidence_snapshot(discounted,item);
  RAISE EXCEPTION 'Inexact order line accepted';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
 UPDATE commerce.order_items SET unit_price_minor=500 WHERE order_id=discounted AND item_id=item;
 version:=finance.return_evidence_version(finance.return_evidence_snapshot(zero_order,item));
 ASSERT finance.attest_return_evidence(op,zero_order,item,version)='409'::jsonb;
 ASSERT finance.attest_return_coupon_evidence(op,zero_order,item,version,true)->>'state'='recorded';
 ASSERT finance.read_partial_inspected_wallet_refund(op,zero_order,item)='409'::jsonb;
 ASSERT finance.refund_partial_inspected_wallet_order(op,zero_order,item,gen_random_uuid(),version,'partial_return_verified')='409'::jsonb;
 snapshot:=finance.return_evidence_snapshot(plain,item);
 ASSERT NOT(snapshot ? 'coupon') AND NOT(snapshot ? 'lines');
 version:=finance.return_evidence_version(snapshot);
 ASSERT finance.attest_return_evidence(op,plain,item,version)->>'state'='recorded',
   'Non-coupon legacy attestation remains valid';
 ASSERT finance.attest_return_coupon_evidence(op,plain,item,version,true)='409'::jsonb;
 ASSERT finance.read_return_payment_evidence_page(op,NULL,NULL,true)->>'couponEvidenceIncluded' IS NULL;
END;
$$;
ROLLBACK;
