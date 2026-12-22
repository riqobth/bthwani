\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (1999501),(1999502),(1999503),(1999504),(1999505);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('19995010-0000-4000-8000-000000000001',1999501),
 ('19995020-0000-4000-8000-000000000001',1999502),
 ('19995030-0000-4000-8000-000000000001',1999503),
 ('19995040-0000-4000-8000-000000000001',1999504),
 ('19995050-0000-4000-8000-000000000001',1999505);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (2999502,1999502,'active'),(2999505,1999505,'active');
INSERT INTO operators.operators(id,person_id,state) VALUES (1999501,1999501,'active'),(1999502,1999502,'active'),(1999504,1999504,'active');
INSERT INTO finance.synthetic_wallet_reviewers(person_id) VALUES (1999501),(1999502);
INSERT INTO finance.synthetic_customer_wallet_bindings(provider,wallet_ref,person_id) VALUES
 ('synthetic-a','99500000-0000-4000-8000-000000000003',1999503),
 ('synthetic-a','99500000-0000-4000-8000-000000000007',1999502);
INSERT INTO finance.synthetic_merchant_wallet_bindings(provider,wallet_ref,person_id,merchant_id) VALUES
 ('synthetic-a','99500000-0000-4000-8000-000000000001',1999502,2999502),
 ('synthetic-a','99500000-0000-4000-8000-000000000005',1999505,2999505);
INSERT INTO finance.synthetic_merchant_wallet_versions(merchant_id,person_id,provider,version,wallet_ref) VALUES
 (2999502,1999502,'synthetic-a',0,'99500000-0000-4000-8000-000000000001'),
 (2999505,1999505,'synthetic-a',0,'99500000-0000-4000-8000-000000000005');
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
 op uuid:='19995010-0000-4000-8000-000000000001';
 owner_id uuid:='19995020-0000-4000-8000-000000000001';
 customer_id uuid:='19995030-0000-4000-8000-000000000001';
 unpriv uuid:='19995040-0000-4000-8000-000000000001';
 other uuid:='19995050-0000-4000-8000-000000000001';
 new_wallet uuid:='99500000-0000-4000-8000-000000000002';
 foreign_wallet uuid:='99500000-0000-4000-8000-000000000003';
 req uuid:='99510000-0000-4000-8000-000000000001';
 req2 uuid:='99510000-0000-4000-8000-000000000002';
 req3 uuid:='99510000-0000-4000-8000-000000000003';
 customer_req uuid:='99510000-0000-4000-8000-000000000004';
 dual_req uuid:='99510000-0000-4000-8000-000000000005';
 proof uuid:='99520000-0000-4000-8000-000000000001';
 expiry timestamptz:=clock_timestamp()+interval '10 minutes';
 r jsonb; approved jsonb;
BEGIN
 ASSERT NOT has_table_privilege(current_user,'finance.synthetic_wallet_owners','INSERT,UPDATE,DELETE');
 ASSERT NOT has_table_privilege(current_user,'finance.synthetic_wallet_request_ids','INSERT,UPDATE,DELETE');
 ASSERT NOT has_table_privilege(current_user,'finance.synthetic_wallet_proof_ids','INSERT,UPDATE,DELETE');
 ASSERT NOT has_table_privilege(current_user,'finance.synthetic_merchant_wallet_bindings','INSERT,UPDATE,DELETE');
 ASSERT NOT has_table_privilege(current_user,'finance.synthetic_merchant_wallet_change_requests','INSERT,UPDATE,DELETE');
 ASSERT NOT has_table_privilege(current_user,'finance.synthetic_merchant_wallet_change_decisions','INSERT,UPDATE,DELETE');
 ASSERT NOT has_table_privilege(current_user,'finance.synthetic_merchant_wallet_versions','INSERT,UPDATE,DELETE');
 BEGIN
  PERFORM finance.request_merchant_synthetic_wallet_change(customer_id,req,'synthetic-a',new_wallet);
  RAISE EXCEPTION 'customer authorized as merchant';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  PERFORM finance.list_merchant_synthetic_wallet_changes(unpriv);
  RAISE EXCEPTION 'unprivileged operator authorized';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 r:=finance.request_merchant_synthetic_wallet_change(owner_id,req,'synthetic-a',new_wallet);
 ASSERT r->>'status'='pending' AND r->>'merchantId'='2999502' AND r->>'personId'='1999502'
   AND r->>'expectedVersion'='0';
 ASSERT finance.request_merchant_synthetic_wallet_change(owner_id,req,'synthetic-a',new_wallet)=r;
 ASSERT finance.merchant_synthetic_wallet_change(owner_id,req)=r;
 ASSERT finance.merchant_synthetic_wallet_change(other,req) IS NULL;
 ASSERT finance.merchant_synthetic_wallet_changes(other)='[]'::jsonb;
 ASSERT finance.merchant_synthetic_wallet_changes(owner_id)=jsonb_build_array(r);
 ASSERT finance.operator_merchant_synthetic_wallet_change(op,req)=r;
 ASSERT jsonb_array_length(finance.list_merchant_synthetic_wallet_changes(op))=1;
 ASSERT finance.customer_synthetic_wallet_change(owner_id,req) IS NULL;
 BEGIN
  PERFORM finance.request_merchant_synthetic_wallet_change(owner_id,req2,'synthetic-a',foreign_wallet);
  RAISE EXCEPTION 'second pending request accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 BEGIN
  PERFORM finance.review_merchant_synthetic_wallet_change(owner_id,req,'approved','verified',proof,owner_id,'synthetic-a',new_wallet,expiry);
  RAISE EXCEPTION 'self approval accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  PERFORM finance.review_merchant_synthetic_wallet_change(op,req,'approved','verified',proof,other,'synthetic-a',new_wallet,expiry);
  RAISE EXCEPTION 'wrong proof subject accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
  PERFORM finance.review_merchant_synthetic_wallet_change(op,req,'approved','verified',proof,owner_id,'synthetic-a',new_wallet,clock_timestamp()+interval '1 hour');
  RAISE EXCEPTION 'overlong proof accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
  PERFORM finance.request_synthetic_wallet_change(customer_id,req,'synthetic-a',new_wallet);
  RAISE EXCEPTION 'cross-role request ID reused';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 -- Reserve a proof for a Customer request; it cannot be reused by a Merchant.
 PERFORM finance.request_synthetic_wallet_change(customer_id,customer_req,'synthetic-a','99500000-0000-4000-8000-000000000004');
 PERFORM finance.review_synthetic_wallet_change(op,customer_req,'approved','verified',proof,customer_id,
   'synthetic-a','99500000-0000-4000-8000-000000000004',expiry);
 BEGIN
  PERFORM finance.review_merchant_synthetic_wallet_change(op,req,'approved','verified',proof,owner_id,'synthetic-a',new_wallet,expiry);
  RAISE EXCEPTION 'cross-role proof reused';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 proof:='99520000-0000-4000-8000-000000000002';
 approved:=finance.review_merchant_synthetic_wallet_change(op,req,'approved','verified',proof,owner_id,'synthetic-a',new_wallet,expiry);
 ASSERT approved->>'status'='approved' AND approved->>'version'='1';
 ASSERT finance.merchant_synthetic_wallet_changes(owner_id)=jsonb_build_array(approved);
 ASSERT jsonb_array_length(finance.list_merchant_synthetic_wallet_changes(op))=0;
 ASSERT finance.review_merchant_synthetic_wallet_change(op,req,'approved','verified',NULL,NULL,NULL,NULL,NULL)=approved;
 BEGIN
  PERFORM finance.review_merchant_synthetic_wallet_change(op,req,'rejected','different',NULL,NULL,NULL,NULL,NULL);
  RAISE EXCEPTION 'conflicting review accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 -- A Merchant-only wallet cannot be credited by the Customer topup path.
 BEGIN
  PERFORM finance.reconcile_synthetic_topup(op,'synthetic-a','99530000-0000-4000-8000-000000000001',new_wallet,'confirmed','YER',100,2,98);
  RAISE EXCEPTION 'merchant wallet credited as customer';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 r:=finance.request_merchant_synthetic_wallet_change(owner_id,req2,'synthetic-a',foreign_wallet);
 ASSERT r->>'expectedVersion'='1';
 BEGIN
  PERFORM finance.review_merchant_synthetic_wallet_change(op,req2,'approved','verified',gen_random_uuid(),owner_id,'synthetic-a',foreign_wallet,expiry);
  RAISE EXCEPTION 'foreign customer wallet reassigned';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 r:=finance.review_merchant_synthetic_wallet_change(op,req2,'rejected','ownership conflict',NULL,NULL,NULL,NULL,NULL);
 ASSERT r->>'status'='rejected';
 ASSERT finance.merchant_synthetic_wallet_changes(owner_id)=jsonb_build_array(r);
 -- Even the same Person cannot use a Customer wallet for Merchant transfers.
 r:=finance.request_merchant_synthetic_wallet_change(owner_id,req3,'synthetic-a','99500000-0000-4000-8000-000000000007');
 ASSERT r->>'status'='pending';
 BEGIN
  PERFORM finance.review_merchant_synthetic_wallet_change(op,req3,'approved','verified',gen_random_uuid(),owner_id,
    'synthetic-a','99500000-0000-4000-8000-000000000007',expiry);
  RAISE EXCEPTION 'customer wallet reused as merchant wallet';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 -- The reverse direction cannot register a Merchant wallet as Customer.
 PERFORM finance.request_synthetic_wallet_change(owner_id,dual_req,'synthetic-a',new_wallet);
 BEGIN
  PERFORM finance.review_synthetic_wallet_change(op,dual_req,'approved','verified',gen_random_uuid(),owner_id,
    'synthetic-a',new_wallet,expiry);
  RAISE EXCEPTION 'merchant wallet reused as customer wallet';
 EXCEPTION WHEN unique_violation THEN NULL; END;
END $$;
RESET ROLE;
-- Check the insertion-time freshness safeguard independently of the review
-- function's earlier check. This also covers a proof that expired while waiting.
DO $$ BEGIN
 BEGIN
  INSERT INTO finance.synthetic_merchant_wallet_change_decisions
    (request_id,reviewer_person_id,decision,reason,proof_id,proof_subject,proof_provider,proof_wallet,proof_expires)
  VALUES ('99510000-0000-4000-8000-000000000003',1999501,'approved','verified',gen_random_uuid(),
    '19995020-0000-4000-8000-000000000001','synthetic-a','99500000-0000-4000-8000-000000000007',
    clock_timestamp()-interval '1 second');
  RAISE EXCEPTION 'expired merchant proof inserted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
  INSERT INTO finance.synthetic_wallet_change_decisions
    (request_id,reviewer_person_id,decision,reason,proof_id,proof_subject,proof_provider,proof_wallet,proof_expires)
  VALUES ('99510000-0000-4000-8000-000000000005',1999501,'approved','verified',gen_random_uuid(),
    '19995020-0000-4000-8000-000000000001','synthetic-a','99500000-0000-4000-8000-000000000002',
    clock_timestamp()-interval '1 second');
  RAISE EXCEPTION 'expired customer proof inserted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
END $$;
UPDATE merchants.merchants SET state='suspended' WHERE id=2999502;
SET LOCAL ROLE scope_runtime;
DO $$ BEGIN
 BEGIN
  PERFORM finance.review_merchant_synthetic_wallet_change('19995010-0000-4000-8000-000000000001',
    '99510000-0000-4000-8000-000000000003','approved','verified',gen_random_uuid(),
    '19995020-0000-4000-8000-000000000001','synthetic-a','99500000-0000-4000-8000-000000000006',
    clock_timestamp()+interval '10 minutes');
  RAISE EXCEPTION 'suspended merchant approved';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  PERFORM finance.merchant_synthetic_wallet_changes('19995020-0000-4000-8000-000000000001');
  RAISE EXCEPTION 'suspended merchant read accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
UPDATE finance.synthetic_wallet_reviewers SET enabled=false WHERE person_id=1999501;
SET LOCAL ROLE scope_runtime;
DO $$ BEGIN
 BEGIN
  PERFORM finance.operator_merchant_synthetic_wallet_change('19995010-0000-4000-8000-000000000001',
    '99510000-0000-4000-8000-000000000001');
  RAISE EXCEPTION 'revoked reviewer read accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
ROLLBACK;
