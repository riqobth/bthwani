\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (1999601),(1999602),(1999603),(1999604),(1999605);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('19996010-0000-4000-8000-000000000001',1999601),
 ('19996020-0000-4000-8000-000000000001',1999602),
 ('19996030-0000-4000-8000-000000000001',1999603),
 ('19996040-0000-4000-8000-000000000001',1999604),
 ('19996050-0000-4000-8000-000000000001',1999605);
INSERT INTO fulfillment.captains(person_id,active,available_until) VALUES
 (1999602,true,NULL),(1999604,false,clock_timestamp()+interval '1 hour');
INSERT INTO operators.operators(id,person_id,state) VALUES
 (1999601,1999601,'active'),(1999602,1999602,'active');
INSERT INTO finance.synthetic_wallet_reviewers(person_id) VALUES (1999601),(1999602);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (2999603,1999603,'active');
INSERT INTO finance.synthetic_customer_wallet_bindings(provider,wallet_ref,person_id) VALUES
 ('synthetic-a','99600000-0000-4000-8000-000000000003',1999602);
INSERT INTO finance.synthetic_merchant_wallet_bindings(provider,wallet_ref,person_id,merchant_id) VALUES
 ('synthetic-a','99600000-0000-4000-8000-000000000004',1999603,2999603);
INSERT INTO finance.synthetic_merchant_wallet_versions(merchant_id,person_id,provider,version,wallet_ref) VALUES
 (2999603,1999603,'synthetic-a',0,'99600000-0000-4000-8000-000000000004');
INSERT INTO finance.synthetic_captain_wallet_bindings(provider,wallet_ref,person_id) VALUES
 ('synthetic-a','99600000-0000-4000-8000-000000000001',1999602);
INSERT INTO finance.synthetic_captain_wallet_versions(person_id,provider,version,wallet_ref) VALUES
 (1999602,'synthetic-a',0,'99600000-0000-4000-8000-000000000001');
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
 op uuid:='19996010-0000-4000-8000-000000000001';
 owner_id uuid:='19996020-0000-4000-8000-000000000001';
 inactive uuid:='19996040-0000-4000-8000-000000000001';
 other uuid:='19996050-0000-4000-8000-000000000001';
 req uuid:='99610000-0000-4000-8000-000000000001';
 req2 uuid:='99610000-0000-4000-8000-000000000002';
 cust_req uuid:='99610000-0000-4000-8000-000000000003';
 merchant_req uuid:='99610000-0000-4000-8000-000000000004';
 new_wallet uuid:='99600000-0000-4000-8000-000000000002';
 proof uuid:='99620000-0000-4000-8000-000000000001';
 expiry timestamptz:=clock_timestamp()+interval '10 minutes';
 r jsonb; approved jsonb;
BEGIN
 ASSERT NOT has_table_privilege(current_user,'finance.synthetic_captain_wallet_bindings','INSERT,UPDATE,DELETE');
 ASSERT NOT has_table_privilege(current_user,'finance.synthetic_captain_wallet_change_requests','INSERT,UPDATE,DELETE');
 ASSERT NOT has_table_privilege(current_user,'finance.synthetic_captain_wallet_change_decisions','INSERT,UPDATE,DELETE');
 ASSERT NOT has_table_privilege(current_user,'finance.synthetic_captain_wallet_versions','INSERT,UPDATE,DELETE');
 BEGIN
  PERFORM finance.request_captain_synthetic_wallet_change(inactive,req,'synthetic-a',new_wallet);
  RAISE EXCEPTION 'inactive captain authorized';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  PERFORM finance.request_captain_synthetic_wallet_change(other,req,'synthetic-a',new_wallet);
  RAISE EXCEPTION 'non-captain authorized';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 r:=finance.request_captain_synthetic_wallet_change(owner_id,req,'synthetic-a',new_wallet);
 ASSERT r->>'status'='pending' AND r->>'personId'='1999602' AND r->>'expectedVersion'='0';
 ASSERT finance.request_captain_synthetic_wallet_change(owner_id,req,'synthetic-a',new_wallet)=r;
 ASSERT finance.captain_synthetic_wallet_change(owner_id,req)=r;
 ASSERT finance.captain_synthetic_wallet_changes(owner_id)=jsonb_build_array(r);
 BEGIN
  PERFORM finance.captain_synthetic_wallet_change(other,req);
  RAISE EXCEPTION 'foreign read authorized';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 ASSERT finance.operator_captain_synthetic_wallet_change(op,req)=r;
 ASSERT jsonb_array_length(finance.list_captain_synthetic_wallet_changes(op))=1;
 BEGIN
  PERFORM finance.request_captain_synthetic_wallet_change(owner_id,req2,'synthetic-a',new_wallet);
  RAISE EXCEPTION 'second pending request accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 BEGIN
  PERFORM finance.review_captain_synthetic_wallet_change(owner_id,req,'approved','verified',proof,owner_id,'synthetic-a',new_wallet,expiry);
  RAISE EXCEPTION 'self review accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  PERFORM finance.review_captain_synthetic_wallet_change(op,req,'approved','verified',proof,other,'synthetic-a',new_wallet,expiry);
  RAISE EXCEPTION 'wrong proof accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
  PERFORM finance.review_captain_synthetic_wallet_change(op,req,'approved','verified',proof,owner_id,'synthetic-a',new_wallet,clock_timestamp()-interval '1 second');
  RAISE EXCEPTION 'expired proof accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
  PERFORM finance.request_synthetic_wallet_change(owner_id,req,'synthetic-a',new_wallet);
  RAISE EXCEPTION 'cross-role request reused';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 PERFORM finance.request_synthetic_wallet_change(owner_id,cust_req,'synthetic-a', '99600000-0000-4000-8000-000000000005');
 PERFORM finance.review_synthetic_wallet_change(op,cust_req,'approved','verified',proof,owner_id,
   'synthetic-a','99600000-0000-4000-8000-000000000005',expiry);
 BEGIN
  PERFORM finance.review_captain_synthetic_wallet_change(op,req,'approved','verified',proof,owner_id,'synthetic-a',new_wallet,expiry);
  RAISE EXCEPTION 'cross-role proof reused';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 approved:=finance.review_captain_synthetic_wallet_change(op,req,'approved','verified',gen_random_uuid(),owner_id,'synthetic-a',new_wallet,expiry);
 ASSERT approved->>'status'='approved' AND approved->>'version'='1';
 ASSERT finance.captain_synthetic_wallet_changes(owner_id)=jsonb_build_array(approved);
 ASSERT finance.review_captain_synthetic_wallet_change(op,req,'approved','verified',NULL,NULL,NULL,NULL,NULL)=approved;
 ASSERT jsonb_array_length(finance.list_captain_synthetic_wallet_changes(op))=0;
 BEGIN
  PERFORM finance.review_captain_synthetic_wallet_change(op,req,'rejected','different',NULL,NULL,NULL,NULL,NULL);
  RAISE EXCEPTION 'conflicting review accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 BEGIN
  PERFORM finance.reconcile_synthetic_topup(op,'synthetic-a','99630000-0000-4000-8000-000000000001',new_wallet,'confirmed','YER',100,2,98);
  RAISE EXCEPTION 'captain wallet credited as customer';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 -- Same-person Customer wallet is still a different beneficiary role.
 r:=finance.request_captain_synthetic_wallet_change(owner_id,req2,'synthetic-a','99600000-0000-4000-8000-000000000003');
 ASSERT r->>'expectedVersion'='1';
 BEGIN
  PERFORM finance.review_captain_synthetic_wallet_change(op,req2,'approved','verified',gen_random_uuid(),owner_id,
   'synthetic-a','99600000-0000-4000-8000-000000000003',expiry);
  RAISE EXCEPTION 'customer wallet reused by captain';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 r:=finance.review_captain_synthetic_wallet_change(op,req2,'rejected','conflict',NULL,NULL,NULL,NULL,NULL);
 ASSERT r->>'status'='rejected';
 -- Merchant request identities and wallets are reserved across roles.
 PERFORM finance.request_merchant_synthetic_wallet_change('19996030-0000-4000-8000-000000000001',merchant_req,
   'synthetic-a','99600000-0000-4000-8000-000000000008');
 BEGIN
  PERFORM finance.request_captain_synthetic_wallet_change(owner_id,merchant_req,'synthetic-a',new_wallet);
  RAISE EXCEPTION 'merchant request ID reused by captain';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 PERFORM finance.request_captain_synthetic_wallet_change(owner_id,'99610000-0000-4000-8000-000000000009',
   'synthetic-a','99600000-0000-4000-8000-000000000004');
 BEGIN
  PERFORM finance.review_captain_synthetic_wallet_change(op,'99610000-0000-4000-8000-000000000009',
    'approved','verified',gen_random_uuid(),owner_id,'synthetic-a','99600000-0000-4000-8000-000000000004',expiry);
  RAISE EXCEPTION 'merchant wallet reused by captain';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 PERFORM finance.review_captain_synthetic_wallet_change(op,'99610000-0000-4000-8000-000000000009',
   'rejected','conflict',NULL,NULL,NULL,NULL,NULL);
 -- Merchant and Customer paths cannot take an existing Captain wallet.
 PERFORM finance.request_synthetic_wallet_change(owner_id,'99610000-0000-4000-8000-000000000005','synthetic-a',new_wallet);
 BEGIN
  PERFORM finance.review_synthetic_wallet_change(op,'99610000-0000-4000-8000-000000000005','approved','verified',
    gen_random_uuid(),owner_id,'synthetic-a',new_wallet,expiry);
  RAISE EXCEPTION 'captain wallet reused by customer';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 r:=finance.request_captain_synthetic_wallet_change(owner_id,'99610000-0000-4000-8000-000000000006','synthetic-a',
   '99600000-0000-4000-8000-000000000007');
 ASSERT r->>'status'='pending';
END $$;
RESET ROLE;
UPDATE fulfillment.captains SET active=false WHERE person_id=1999602;
SET LOCAL ROLE scope_runtime;
DO $$ BEGIN
 BEGIN
  PERFORM finance.review_captain_synthetic_wallet_change('19996010-0000-4000-8000-000000000001',
    '99610000-0000-4000-8000-000000000006','approved','verified',gen_random_uuid(),
    '19996020-0000-4000-8000-000000000001','synthetic-a','99600000-0000-4000-8000-000000000007',
    clock_timestamp()+interval '10 minutes');
  RAISE EXCEPTION 'suspended captain approved';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  PERFORM finance.captain_synthetic_wallet_changes('19996020-0000-4000-8000-000000000001');
  RAISE EXCEPTION 'suspended captain read accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
UPDATE finance.synthetic_wallet_reviewers SET enabled=false WHERE person_id=1999601;
SET LOCAL ROLE scope_runtime;
DO $$ BEGIN
 BEGIN
  PERFORM finance.operator_captain_synthetic_wallet_change('19996010-0000-4000-8000-000000000001',
    '99610000-0000-4000-8000-000000000001');
  RAISE EXCEPTION 'revoked reviewer read accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
ROLLBACK;
