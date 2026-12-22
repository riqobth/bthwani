\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (1999801),(1999802),(1999803),(1999804);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('19998010-0000-4000-8000-000000000001',1999801),
 ('19998020-0000-4000-8000-000000000001',1999802),
 ('19998030-0000-4000-8000-000000000001',1999803),
 ('19998040-0000-4000-8000-000000000001',1999804);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (2999802,1999802,'active'),(2999804,1999804,'active');
INSERT INTO operators.operators(id,person_id,state) VALUES (1999801,1999801,'active'),(1999802,1999802,'active'),(1999803,1999803,'active');
INSERT INTO finance.synthetic_payout_reviewers(person_id) VALUES (1999801),(1999802);
INSERT INTO finance.synthetic_wallet_reviewers(person_id) VALUES (1999801);
INSERT INTO finance.synthetic_merchant_wallet_bindings(provider,wallet_ref,person_id,merchant_id) VALUES
 ('synthetic-a','99800000-0000-4000-8000-000000000001',1999802,2999802),
 ('synthetic-a','99800000-0000-4000-8000-000000000004',1999804,2999804);
INSERT INTO finance.synthetic_merchant_wallet_versions(merchant_id,person_id,provider,version,wallet_ref) VALUES
 (2999802,1999802,'synthetic-a',0,'99800000-0000-4000-8000-000000000001'),
 (2999804,1999804,'synthetic-a',0,'99800000-0000-4000-8000-000000000004');
-- Isolated owner seeds synthetic balances without invoking a live payment provider.
SELECT finance.ensure_account('merchant',2999802,'available','YER');
UPDATE finance.accounts SET balance_minor=1000
  WHERE owner_type='merchant' AND owner_id=2999802 AND account_kind='available' AND currency='YER';
SELECT finance.ensure_account('platform',0,'clearing','YER');
CREATE TEMP TABLE payout_clearing_before AS
 SELECT balance_minor FROM finance.accounts
 WHERE owner_type='platform' AND owner_id=0 AND account_kind='clearing' AND currency='YER';
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
 op uuid:='19998010-0000-4000-8000-000000000001';
 owner_id uuid:='19998020-0000-4000-8000-000000000001';
 unpriv uuid:='19998030-0000-4000-8000-000000000001';
 other uuid:='19998040-0000-4000-8000-000000000001';
 req uuid:='99810000-0000-4000-8000-000000000001';
 reject_req uuid:='99810000-0000-4000-8000-000000000002';
 fail_req uuid:='99810000-0000-4000-8000-000000000003';
 wallet uuid:='99800000-0000-4000-8000-000000000001';
 replacement uuid:='99800000-0000-4000-8000-000000000002';
 change_req uuid:='99820000-0000-4000-8000-000000000001';
 r jsonb; approved jsonb; final_result jsonb;
BEGIN
 ASSERT NOT has_table_privilege(current_user,'finance.synthetic_merchant_payouts','INSERT,UPDATE,DELETE');
 ASSERT NOT has_table_privilege(current_user,'finance.synthetic_merchant_payout_reviews','INSERT,UPDATE,DELETE');
 ASSERT NOT has_table_privilege(current_user,'finance.synthetic_merchant_payout_results','INSERT,UPDATE,DELETE');
 ASSERT NOT has_table_privilege(current_user,'finance.synthetic_payout_reviewers','INSERT,UPDATE,DELETE');
 BEGIN
  PERFORM finance.list_synthetic_payouts(unpriv);
  RAISE EXCEPTION 'ungranted operator allowed';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  PERFORM finance.request_merchant_synthetic_payout(unpriv,req,'synthetic-a','YER',100,0);
  RAISE EXCEPTION 'operator allowed as merchant';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 r:=finance.request_merchant_synthetic_payout(owner_id,req,'synthetic-a','YER',400,0);
 ASSERT r->>'status'='pending' AND r->>'bindingVersion'='0' AND r->>'walletReference'=wallet::text
   AND r->>'merchantId'='2999802' AND r->>'holdEntryId' IS NOT NULL AND r->'settlementEntryId'='null'::jsonb;
 ASSERT finance.request_merchant_synthetic_payout(owner_id,req,'synthetic-a','YER',400,0)=r;
 ASSERT finance.merchant_synthetic_payout(owner_id,req)=r;
 ASSERT finance.merchant_synthetic_payout(other,req) IS NULL;
 ASSERT finance.merchant_synthetic_payouts(other)='[]'::jsonb;
 ASSERT finance.operator_synthetic_payout(op,req)=r;
 ASSERT finance.synthetic_payout_dispatch(op,req)->>'ownerSubject'=owner_id::text;
 BEGIN
  PERFORM finance.synthetic_payout_dispatch(owner_id,req);
  RAISE EXCEPTION 'self dispatch accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 ASSERT finance.cancel_merchant_synthetic_payout(owner_id,req)=r;
 ASSERT finance.cancel_merchant_synthetic_payout(owner_id,'99810000-0000-4000-8000-000000000007') = 'null'::jsonb;
 ASSERT finance.cancel_merchant_synthetic_payout(owner_id,'99810000-0000-4000-8000-000000000007') = 'null'::jsonb;
 BEGIN
  PERFORM finance.request_merchant_synthetic_payout(owner_id,'99810000-0000-4000-8000-000000000007','synthetic-a','YER',10,0);
  RAISE EXCEPTION 'delayed canceled request accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 BEGIN
  PERFORM finance.cancel_merchant_synthetic_payout(other,'99810000-0000-4000-8000-000000000007');
  RAISE EXCEPTION 'foreign cancellation accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 ASSERT jsonb_array_length(finance.list_synthetic_payouts(op))=1;
 BEGIN
  PERFORM finance.request_merchant_synthetic_payout(owner_id,req,'synthetic-a','YER',401,0);
  RAISE EXCEPTION 'mutated request accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 BEGIN
  PERFORM finance.request_merchant_synthetic_payout(owner_id,'99810000-0000-4000-8000-000000000004','synthetic-a','YER',601,0);
  RAISE EXCEPTION 'overspend accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 BEGIN
  PERFORM finance.review_synthetic_payout(owner_id,req,'approved','verified');
  RAISE EXCEPTION 'self approval accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  PERFORM finance.apply_synthetic_payout_result(op,req,'synthetic-a',wallet,owner_id,'YER',400,'confirmed');
  RAISE EXCEPTION 'unapproved payout settled';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 approved:=finance.review_synthetic_payout(op,req,'approved','verified');
 ASSERT approved->>'status'='approved';
 ASSERT finance.review_synthetic_payout(op,req,'approved','verified')=approved;
 BEGIN
  PERFORM finance.review_synthetic_payout(op,req,'rejected','different');
  RAISE EXCEPTION 'conflicting decision accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 -- Changing the current wallet must not alter an outstanding payout destination.
 PERFORM finance.request_merchant_synthetic_wallet_change(owner_id,change_req,'synthetic-a',replacement);
 PERFORM finance.review_merchant_synthetic_wallet_change(op,change_req,'approved','verified',gen_random_uuid(),owner_id,
   'synthetic-a',replacement,clock_timestamp()+interval '10 minutes');
 ASSERT finance.synthetic_payout_dispatch(op,req)->>'walletReference'=wallet::text;
 ASSERT finance.merchant_synthetic_payout_destinations(owner_id)=jsonb_build_array(
   jsonb_build_object('provider','synthetic-a','walletReference',replacement,'bindingVersion',1));
 ASSERT finance.request_merchant_synthetic_payout(owner_id,req,'synthetic-a','YER',400,0)=approved;
 BEGIN
  PERFORM finance.request_merchant_synthetic_payout(owner_id,'99810000-0000-4000-8000-000000000006','synthetic-a','YER',10,0);
  RAISE EXCEPTION 'stale destination accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 BEGIN
  PERFORM finance.apply_synthetic_payout_result(op,req,'synthetic-a',replacement,owner_id,'YER',400,'confirmed');
  RAISE EXCEPTION 'wrong destination accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 BEGIN
  PERFORM finance.apply_synthetic_payout_result(op,req,'synthetic-a',wallet,other,'YER',400,'confirmed');
  RAISE EXCEPTION 'wrong owner accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 BEGIN
  PERFORM finance.apply_synthetic_payout_result(op,req,'synthetic-a',wallet,owner_id,'YER',401,'confirmed');
  RAISE EXCEPTION 'wrong amount accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 ASSERT finance.apply_synthetic_payout_result(op,req,'synthetic-a',wallet,owner_id,'YER',400,'pending')=approved;
 ASSERT finance.apply_synthetic_payout_result(op,req,'synthetic-a',wallet,owner_id,'YER',400,'pending')=approved;
 final_result:=finance.apply_synthetic_payout_result(op,req,'synthetic-a',wallet,owner_id,'YER',400,'confirmed');
 ASSERT final_result->>'status'='confirmed' AND final_result->>'settlementEntryId' IS NOT NULL;
 ASSERT finance.apply_synthetic_payout_result(op,req,'synthetic-a',wallet,owner_id,'YER',400,'confirmed')=final_result;
 BEGIN
  PERFORM finance.apply_synthetic_payout_result(op,req,'synthetic-a',wallet,owner_id,'YER',400,'failed');
  RAISE EXCEPTION 'conflicting terminal result accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 r:=finance.request_merchant_synthetic_payout(owner_id,reject_req,'synthetic-a','YER',200,1);
 ASSERT r->>'bindingVersion'='1' AND r->>'walletReference'=replacement::text;
 r:=finance.review_synthetic_payout(op,reject_req,'rejected','verification failed');
 ASSERT r->>'status'='rejected' AND r->>'settlementEntryId' IS NOT NULL;
 ASSERT finance.review_synthetic_payout(op,reject_req,'rejected','verification failed')=r;
 r:=finance.request_merchant_synthetic_payout(owner_id,fail_req,'synthetic-a','YER',300,1);
 PERFORM finance.review_synthetic_payout(op,fail_req,'approved','verified');
 r:=finance.apply_synthetic_payout_result(op,fail_req,'synthetic-a',replacement,owner_id,'YER',300,'failed');
 ASSERT r->>'status'='failed' AND r->>'settlementEntryId' IS NOT NULL;
 ASSERT jsonb_array_length(finance.merchant_synthetic_payouts(owner_id))=3;
END $$;
RESET ROLE;
DO $$ BEGIN
 ASSERT (SELECT balance_minor FROM finance.accounts WHERE owner_type='merchant' AND owner_id=2999802 AND account_kind='available' AND currency='YER')=600;
 ASSERT (SELECT balance_minor FROM finance.accounts WHERE owner_type='merchant' AND owner_id=2999802 AND account_kind='payout_escrow' AND currency='YER')=0;
 ASSERT (SELECT balance_minor FROM finance.accounts WHERE owner_type='platform' AND owner_id=0 AND account_kind='clearing' AND currency='YER')=
   (SELECT balance_minor+400 FROM payout_clearing_before);
 ASSERT NOT EXISTS (SELECT p.entry_id FROM finance.postings p JOIN finance.journal_entries j ON j.id=p.entry_id
   WHERE j.reference_type IN ('payout_hold','payout_release','payout_settle') AND j.reference_id=2999802
   GROUP BY p.entry_id HAVING sum(p.amount_minor)<>0 OR count(*)<>2);
 ASSERT (SELECT count(*) FROM finance.journal_entries WHERE reference_id=2999802
   AND reference_type IN ('payout_hold','payout_release','payout_settle'))=6;
END $$;
UPDATE merchants.merchants SET state='suspended' WHERE id=2999802;
UPDATE finance.synthetic_payout_reviewers SET enabled=false WHERE person_id=1999801;
SET LOCAL ROLE scope_runtime;
DO $$ BEGIN
 BEGIN
  PERFORM finance.request_merchant_synthetic_payout('19998020-0000-4000-8000-000000000001',
   '99810000-0000-4000-8000-000000000005','synthetic-a','YER',1,1);
  RAISE EXCEPTION 'suspended merchant accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  PERFORM finance.synthetic_payout_dispatch('19998010-0000-4000-8000-000000000001','99810000-0000-4000-8000-000000000001');
  RAISE EXCEPTION 'revoked reviewer accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
ROLLBACK;
