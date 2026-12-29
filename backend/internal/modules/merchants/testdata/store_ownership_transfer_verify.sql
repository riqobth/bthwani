-- Synthetic transfer, historical beneficiaries, independent consent and return transfer.
-- Disposable checkout threshold integration fixture.
BEGIN;
DO $test$
DECLARE
 op uuid:='00000000-0000-4000-8000-000000929003';
 a uuid:='00000000-0000-4000-8000-000000929002';
 b uuid:='00000000-0000-4000-8000-000000929010';
 customer uuid:='00000000-0000-4000-8000-000000929001';
 agreement uuid:=gen_random_uuid(); pending uuid:=gen_random_uuid();
 funding uuid:=gen_random_uuid(); funding_b uuid:=gen_random_uuid();
 request uuid:=gen_random_uuid(); return_request uuid:=gen_random_uuid(); evidence jsonb; receipt jsonb; result jsonb; proposal jsonb;
 first_order bigint; second_order bigint; epoch bigint; business_revision bigint;
BEGIN
 INSERT INTO identity.people(id) VALUES(929010);
 INSERT INTO identity.identity_links(provider_subject,person_id) VALUES(b,929010);
 INSERT INTO merchants.merchants(id,person_id,state) VALUES(929010,929010,'active');
 INSERT INTO merchants.store_business_versions(merchant_id,revision) VALUES(929002,1);
 INSERT INTO merchants.store_business_groups(id,merchant_id)
 VALUES('00000000-0000-4000-8000-000000929011',929002);
 INSERT INTO merchants.store_business_members(store_id,merchant_id,group_id)
 VALUES(929002,929002,'00000000-0000-4000-8000-000000929011');
 SELECT generation INTO epoch FROM identity.staff_store_epochs WHERE store_id=929002;
 SELECT revision INTO business_revision FROM merchants.store_business_versions WHERE merchant_id=929002;
 evidence:=jsonb_build_object('fromVerificationRef',gen_random_uuid(),'fromConsentRef',gen_random_uuid(),
  'toVerificationRef',gen_random_uuid(),'toConsentRef',gen_random_uuid(),'obligationsReviewRef',gen_random_uuid());
 IF merchants.store_ownership_status(a,929002)<>'403'::jsonb
  OR merchants.transfer_store_ownership(a,929002,request,0,929002,929010,evidence,'Synthetic review')<>'403'::jsonb
  OR merchants.transfer_store_ownership(op,929002,request,0,929002,929010,'{}','Synthetic review')<>'400'::jsonb
 THEN RAISE EXCEPTION 'Transfer authorization or validation failed'; END IF;
 INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
 VALUES(agreement,929002,'USD',500,'order_total','platform','wallet','truncate_minor',
  tstzrange(now()-interval '1 hour',now()+interval '1 hour','[)'),'synthetic_preview'),
 (pending,929002,'USD',500,'order_total','platform','wallet','truncate_minor',
  tstzrange(now()+interval '2 hours',now()+interval '3 hours','[)'),'synthetic_preview');
 IF finance.consent_merchant_agreement_version(a,929002,agreement) IS NULL THEN
  RAISE EXCEPTION 'Initial agreement consent failed'; END IF;
 INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
 VALUES(agreement,929002,929003,gen_random_uuid());
 INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
 SELECT id,store_id,currency,effective,929003,gen_random_uuid() FROM finance.store_agreement_versions WHERE id=agreement;
 SELECT value INTO result FROM jsonb_array_elements(finance.list_merchant_agreement_versions(a,929002))
 WHERE value->>'versionId'=agreement::text;
 IF result->>'consented' IS DISTINCT FROM 'true' OR result->>'reviewed' IS DISTINCT FROM 'true'
  OR result->>'scheduled' IS DISTINCT FROM 'true'
  OR finance.list_merchant_agreement_versions(b,929002) IS NOT NULL
 THEN RAISE EXCEPTION 'Owner agreement read or authorization failed: %',result; END IF;
 PERFORM finance.propose_delivery_funding(op,929002,'USD',funding,NULL,'store');
 result:=finance.consent_delivery_funding(a,929002,funding);
 IF jsonb_typeof(result)<>'object' THEN RAISE EXCEPTION 'Initial funding consent failed: %',result; END IF;
 result:=finance.activate_delivery_funding(op,funding,gen_random_uuid());
 IF jsonb_typeof(result)<>'object' OR finance.checkout_delivery_funding(929002,'USD') IS NULL
 THEN RAISE EXCEPTION 'Initial funding activation failed: %',result; END IF;
 first_order:=commerce.create_order_with_tender(customer,929002,gen_random_uuid(),ARRAY[929002::bigint],ARRAY[1],
  'delivery',929002,'Address','Recipient','store',NULL,NULL,NULL,'wallet',false);
 IF first_order<=0 THEN RAISE EXCEPTION 'Initial checkout failed: %',first_order; END IF;
 IF merchants.transfer_store_ownership(op,929002,request,0,929002,929010,evidence,'Synthetic review')<>'409'::jsonb
 THEN RAISE EXCEPTION 'Unverified transfer was accepted'; END IF;
 proposal:=merchants.propose_store_transfer(op,929002,request,0,929002,929010,
  (evidence->>'fromVerificationRef')::uuid,(evidence->>'toVerificationRef')::uuid,
  (evidence->>'obligationsReviewRef')::uuid,'Synthetic review',
  merchants.transfer_obligations_preview(op,929002)->>'obligationsSnapshot');
 IF proposal->>'verifiedByPersonId' IS NULL OR merchants.consent_store_transfer(customer,request)<>'404'::jsonb
  OR merchants.transfer_store_ownership(op,929002,request,0,929002,929010,evidence,'Synthetic review')<>'409'::jsonb
 THEN RAISE EXCEPTION 'Proposal authorization or consent gate failed'; END IF;
 IF merchants.propose_store_transfer(op,929002,gen_random_uuid(),0,929002,929010,
  gen_random_uuid(),gen_random_uuid(),gen_random_uuid(),'Synthetic review','{}')<>'409'::jsonb
 THEN RAISE EXCEPTION 'Stale obligation snapshot accepted'; END IF;
 IF merchants.merchant_transfer_proposal(b)->>'requestId' IS DISTINCT FROM request::text
 THEN RAISE EXCEPTION 'New owner cannot read proposal'; END IF;
 PERFORM merchants.consent_store_transfer(a,request);
 proposal:=merchants.consent_store_transfer(b,request);
 evidence:=evidence || jsonb_build_object('fromConsentRef',proposal->>'fromConsentRef','toConsentRef',proposal->>'toConsentRef');
 receipt:=merchants.transfer_store_ownership(op,929002,request,0,929002,929010,evidence,'Synthetic review');
 IF receipt->>'revision' IS DISTINCT FROM '1'
  OR merchants.transfer_store_ownership(op,929002,request,0,929002,929010,evidence,'Synthetic review') IS DISTINCT FROM receipt
  OR merchants.store_ownership_receipt_read(op,929002,request) IS DISTINCT FROM receipt
  OR merchants.transfer_store_ownership(op,929002,request,0,929002,929010,evidence,'Different')<>'409'::jsonb
 THEN RAISE EXCEPTION 'Transfer or replay failed: %',receipt; END IF;
 IF NOT EXISTS(SELECT FROM identity.store_access_grants WHERE store_id=929002 AND person_id=929002 AND revoked_at IS NOT NULL)
  OR NOT EXISTS(SELECT FROM identity.store_access_grants WHERE store_id=929002 AND person_id=929010 AND revoked_at IS NULL)
  OR EXISTS(SELECT FROM merchants.store_business_members WHERE store_id=929002)
  OR (SELECT revision FROM merchants.store_business_versions WHERE merchant_id=929002)<>business_revision+1
  OR (SELECT generation FROM identity.staff_store_epochs WHERE store_id=929002)<=epoch
  OR (SELECT merchant_id FROM finance.order_beneficiaries WHERE order_id=first_order)<>929002
 THEN RAISE EXCEPTION 'Transfer access, business, staff or historical beneficiary failed'; END IF;
 IF (SELECT payment_mode FROM finance.checkout_agreement_at(929002,'USD',now())) IS NOT NULL
  OR finance.checkout_delivery_funding(929002,'USD') IS NOT NULL
 THEN RAISE EXCEPTION 'Old owner consent survived transfer'; END IF;
 SELECT value INTO result FROM jsonb_array_elements(finance.list_merchant_agreement_versions(b,929002))
 WHERE value->>'versionId'=agreement::text;
 IF finance.list_merchant_agreement_versions(a,929002) IS NOT NULL
  OR result->>'consented' IS DISTINCT FROM 'false' OR result->>'reviewed' IS DISTINCT FROM 'false'
  OR result->>'scheduled' IS DISTINCT FROM 'false'
 THEN RAISE EXCEPTION 'Transferred agreement read reused prior consent: %',result; END IF;
 result:=to_jsonb(finance.consent_merchant_agreement_version(b,929002,agreement));
 IF result IS NULL THEN RAISE EXCEPTION 'New owner consent failed'; END IF;
 SELECT value INTO result FROM jsonb_array_elements(finance.list_merchant_agreement_versions(b,929002))
 WHERE value->>'versionId'=agreement::text;
 IF result->>'consented' IS DISTINCT FROM 'true' OR result->>'reviewed' IS DISTINCT FROM 'true'
  OR result->>'scheduled' IS DISTINCT FROM 'true'
 THEN RAISE EXCEPTION 'New owner agreement read failed: %',result; END IF;
 IF (SELECT payment_mode FROM finance.checkout_agreement_at(929002,'USD',now())) IS DISTINCT FROM 'wallet'
  OR finance.consent_merchant_agreement_version(a,929002,agreement) IS NOT NULL
 THEN RAISE EXCEPTION 'New owner consent or old owner denial failed'; END IF;
 -- Settlement and any subsequent refund remain with the original beneficiary.
 result:=to_jsonb(finance.ensure_account('customer',929001,'available','USD'));
 UPDATE finance.accounts SET balance_minor=balance_minor+1000 WHERE id=(result::text)::bigint;
 IF finance.hold_order_payment_fenced(customer,first_order,gen_random_uuid(),1,100,'USD')<=0
 THEN RAISE EXCEPTION 'Historical order hold failed'; END IF;
 UPDATE commerce.orders SET status='completed' WHERE id=first_order;
 epoch:=finance.settle_completed_order(op,929002,first_order,500);
 IF epoch<=0 OR NOT finance.order_settlement_postings_evidence(first_order) OR NOT EXISTS(
  SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id WHERE p.entry_id=epoch
   AND a.owner_type='merchant' AND a.owner_id=929002 AND a.account_kind='available' AND p.amount_minor=95)
 THEN RAISE EXCEPTION 'Historical settlement credited wrong beneficiary'; END IF;
 INSERT INTO finance.synthetic_refund_approvers(person_id) VALUES(929003);
 PERFORM commerce.request_after_delivery_review(customer,first_order,'wrong_item');
 PERFORM commerce.ack_after_delivery_review(b,929002,first_order);
 PERFORM commerce.record_return_inspection(b,929002,first_order,929002,'receive',1,NULL);
 PERFORM commerce.record_return_inspection(b,929002,first_order,929002,'inspect',NULL,'apparently_intact');
 result:=finance.attest_return_coupon_evidence(op,first_order,929002,
  finance.return_evidence_version(finance.return_evidence_snapshot(first_order,929002)),false);
 IF result->>'state' IS DISTINCT FROM 'recorded' THEN RAISE EXCEPTION 'Historical refund attestation failed: %',result; END IF;
 result:=finance.inspected_wallet_refund_candidate(first_order,929002);
 IF result->>'evidenceVersion' IS NULL THEN RAISE EXCEPTION 'Historical refund evidence failed: %',result; END IF;
 result:=finance.refund_inspected_wallet_order(op,first_order,929002,gen_random_uuid(),
  result->>'evidenceVersion','full_return_verified');
 IF result->>'amountMinor' IS DISTINCT FROM '100' OR NOT EXISTS(
  SELECT FROM finance.journal_entries j JOIN finance.postings p ON p.entry_id=j.id
  JOIN finance.accounts a ON a.id=p.account_id WHERE j.reference_type='order_refund' AND j.reference_id=first_order
   AND a.owner_type='merchant' AND a.owner_id=929002 AND p.amount_minor=-95)
 THEN RAISE EXCEPTION 'Historical refund debited wrong beneficiary: %',result; END IF;
 -- A reviewer cannot be the current owner even for a previously pending version.
 BEGIN
  INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
  VALUES(pending,929002,929010,gen_random_uuid());
  RAISE EXCEPTION 'Owner was permitted to review';
 EXCEPTION WHEN check_violation THEN NULL; END;
 PERFORM finance.propose_delivery_funding(op,929002,'USD',funding_b,funding,'platform');
 result:=finance.consent_delivery_funding(b,929002,funding_b);
 IF jsonb_typeof(result)<>'object' THEN RAISE EXCEPTION 'New funding consent failed: %',result; END IF;
 result:=finance.activate_delivery_funding(op,funding_b,gen_random_uuid());
 IF jsonb_typeof(result)<>'object' OR finance.checkout_delivery_funding(929002,'USD') IS NULL
 THEN RAISE EXCEPTION 'New funding activation failed: %',result; END IF;
 second_order:=commerce.create_order_with_tender(customer,929002,gen_random_uuid(),ARRAY[929002::bigint],ARRAY[1],
  'delivery',929002,'Address','Recipient','store',NULL,NULL,NULL,'wallet',false);
 IF second_order<=0 OR (SELECT merchant_id FROM finance.order_beneficiaries WHERE order_id=second_order)<>929010
 THEN RAISE EXCEPTION 'New checkout beneficiary failed: %',second_order; END IF;
 proposal:=merchants.propose_store_transfer(op,929002,return_request,1,929010,929002,
  gen_random_uuid(),gen_random_uuid(),gen_random_uuid(),'Synthetic return',
  merchants.transfer_obligations_preview(op,929002)->>'obligationsSnapshot');
 IF proposal->>'requestId' IS DISTINCT FROM return_request::text
 THEN RAISE EXCEPTION 'Return proposal failed: %',proposal; END IF;
 PERFORM merchants.consent_store_transfer(b,return_request);
 proposal:=merchants.consent_store_transfer(a,return_request);
 evidence:=jsonb_build_object('fromVerificationRef',proposal->>'fromVerificationRef',
  'toVerificationRef',proposal->>'toVerificationRef','obligationsReviewRef',proposal->>'obligationsReviewRef',
  'fromConsentRef',proposal->>'fromConsentRef','toConsentRef',proposal->>'toConsentRef');
 receipt:=merchants.transfer_store_ownership(op,929002,return_request,1,929010,929002,evidence,'Synthetic return');
 IF receipt->>'revision' IS DISTINCT FROM '2'
  OR (SELECT payment_mode FROM finance.checkout_agreement_at(929002,'USD',now())) IS NOT NULL
  OR finance.checkout_delivery_funding(929002,'USD') IS NOT NULL
  OR finance.activate_delivery_funding(op,funding_b,gen_random_uuid())<>'409'::jsonb
 THEN RAISE EXCEPTION 'Return transfer reused prior consent: %',receipt; END IF;
 result:=to_jsonb(finance.consent_merchant_agreement_version(a,929002,agreement));
 IF result IS NULL THEN RAISE EXCEPTION 'Return owner consent failed'; END IF;
 IF (SELECT payment_mode FROM finance.checkout_agreement_at(929002,'USD',now())) IS DISTINCT FROM 'wallet'
  OR (SELECT merchant_id FROM finance.order_beneficiaries WHERE order_id=second_order)<>929010
 THEN RAISE EXCEPTION 'Fresh consent or historical beneficiary failed'; END IF;
 BEGIN
  UPDATE finance.order_beneficiaries SET merchant_id=929010 WHERE order_id=first_order;
  RAISE EXCEPTION 'Beneficiary was mutable';
 EXCEPTION WHEN check_violation THEN NULL; END;
END;
$test$;
ROLLBACK;
