\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (99401),(99402),(99403),(99404);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('99401000-0000-4000-8000-000000000001',99401),
 ('99402000-0000-4000-8000-000000000001',99402),
 ('99403000-0000-4000-8000-000000000001',99403),
 ('99404000-0000-4000-8000-000000000001',99404);
INSERT INTO operators.operators(id,person_id,state) VALUES
 (99401,99401,'active'),(99402,99402,'active'),(99404,99404,'active');
INSERT INTO finance.synthetic_wallet_reviewers(person_id) VALUES (99401),(99402);
INSERT INTO finance.synthetic_customer_wallet_bindings(provider,wallet_ref,person_id) VALUES
 ('synthetic-a','99400000-0000-4000-8000-000000000001',99402),
 ('synthetic-a','99400000-0000-4000-8000-000000000003',99403);
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
 op uuid:='99401000-0000-4000-8000-000000000001';
 owner_id uuid:='99402000-0000-4000-8000-000000000001';
 other uuid:='99403000-0000-4000-8000-000000000001';
 unpriv uuid:='99404000-0000-4000-8000-000000000001';
 old_wallet uuid:='99400000-0000-4000-8000-000000000001';
 new_wallet uuid:='99400000-0000-4000-8000-000000000002';
 foreign_wallet uuid:='99400000-0000-4000-8000-000000000003';
 req uuid:='99410000-0000-4000-8000-000000000001';
 stale uuid:='99410000-0000-4000-8000-000000000002';
 conflict uuid:='99410000-0000-4000-8000-000000000003';
 proof uuid:='99420000-0000-4000-8000-000000000001';
 expiry timestamptz:=clock_timestamp()+interval '10 minutes';
 r jsonb; approved jsonb;
BEGIN
 ASSERT NOT has_table_privilege(current_user,'finance.synthetic_wallet_reviewers','INSERT,UPDATE,DELETE');
 ASSERT NOT has_table_privilege(current_user,'finance.synthetic_wallet_change_requests','INSERT,UPDATE,DELETE');
 ASSERT NOT has_table_privilege(current_user,'finance.synthetic_wallet_change_decisions','INSERT,UPDATE,DELETE');
 ASSERT NOT has_table_privilege(current_user,'finance.synthetic_customer_wallet_versions','INSERT,UPDATE,DELETE');
 ASSERT finance.authorize_synthetic_wallet_reviewer(op);
 BEGIN
  PERFORM finance.authorize_synthetic_wallet_reviewer(unpriv);
  RAISE EXCEPTION 'unprivileged operator authorized';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 r:=finance.request_synthetic_wallet_change(owner_id,req,'synthetic-a',new_wallet);
 ASSERT r->>'status'='pending' AND r->>'expectedVersion'='0' AND r->'version'='null'::jsonb;
 ASSERT finance.request_synthetic_wallet_change(owner_id,req,'synthetic-a',new_wallet)=r;
 ASSERT finance.customer_synthetic_wallet_change(owner_id,req)=r;
 ASSERT finance.customer_synthetic_wallet_change(other,req) IS NULL;
 ASSERT finance.customer_synthetic_wallet_changes(owner_id)=jsonb_build_array(r);
 ASSERT finance.customer_synthetic_wallet_changes(other)='[]'::jsonb;
 ASSERT finance.operator_synthetic_wallet_change(op,req)=r;
 ASSERT jsonb_array_length(finance.list_synthetic_wallet_changes(op))=1;
 BEGIN
  PERFORM finance.request_synthetic_wallet_change(owner_id,req,'synthetic-a',foreign_wallet);
  RAISE EXCEPTION 'mutated intent accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 BEGIN
  PERFORM finance.review_synthetic_wallet_change(owner_id,req,'approved','verified',proof,owner_id,'synthetic-a',new_wallet,expiry);
  RAISE EXCEPTION 'self approval accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  PERFORM finance.review_synthetic_wallet_change(op,req,'approved','verified',proof,other,'synthetic-a',new_wallet,expiry);
  RAISE EXCEPTION 'wrong proof subject accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
  PERFORM finance.review_synthetic_wallet_change(op,req,'approved','verified',proof,owner_id,'synthetic-a',new_wallet,clock_timestamp()-interval '1 second');
  RAISE EXCEPTION 'expired proof accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
  PERFORM finance.review_synthetic_wallet_change(op,req,'approved','verified',proof,owner_id,'synthetic-a',new_wallet,clock_timestamp()+interval '1 hour');
  RAISE EXCEPTION 'overlong proof accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
  PERFORM finance.review_synthetic_wallet_change(op,req,'rejected','',NULL,NULL,NULL,NULL,NULL);
  RAISE EXCEPTION 'empty reason accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
  PERFORM finance.request_synthetic_wallet_change(owner_id,stale,'synthetic-a','99400000-0000-4000-8000-000000000004');
  RAISE EXCEPTION 'second pending request accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 -- A transfer already observed as pending retains its original owner.
 PERFORM finance.reconcile_synthetic_topup(op,'synthetic-a','99430000-0000-4000-8000-000000000001',old_wallet,'pending','YER',100,2,98);
 approved:=finance.review_synthetic_wallet_change(op,req,'approved','contact and ownership verified',proof,owner_id,'synthetic-a',new_wallet,expiry);
 ASSERT approved->>'status'='approved' AND approved->>'version'='1';
 ASSERT jsonb_array_length(finance.list_synthetic_wallet_changes(op))=0;
 ASSERT finance.customer_synthetic_wallet_changes(owner_id)=jsonb_build_array(approved);
 ASSERT finance.customer_synthetic_wallet_changes(other)='[]'::jsonb;
 ASSERT finance.operator_synthetic_wallet_change(op,req)=approved;
 ASSERT finance.review_synthetic_wallet_change(op,req,'approved','contact and ownership verified',NULL,NULL,NULL,NULL,NULL)=approved;
 ASSERT finance.customer_synthetic_wallet_change(owner_id,req)=approved;
 BEGIN
  PERFORM finance.review_synthetic_wallet_change(op,req,'rejected','different',NULL,NULL,NULL,NULL,NULL);
  RAISE EXCEPTION 'conflicting replay accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 -- A rejected request releases the slot without changing the active wallet.
 r:=finance.request_synthetic_wallet_change(owner_id,stale,'synthetic-a','99400000-0000-4000-8000-000000000004');
 ASSERT r->>'expectedVersion'='1';
 ASSERT finance.customer_synthetic_wallet_changes(owner_id)=jsonb_build_array(r);
 r:=finance.review_synthetic_wallet_change(op,stale,'rejected','superseded',NULL,NULL,NULL,NULL,NULL);
 ASSERT r->>'status'='rejected' AND r->'version'='null'::jsonb;
 ASSERT finance.customer_synthetic_wallet_changes(owner_id)=jsonb_build_array(r);
 ASSERT finance.customer_synthetic_wallet_changes(other)='[]'::jsonb;
 ASSERT jsonb_array_length(finance.list_synthetic_wallet_changes(op))=0;
 ASSERT finance.review_synthetic_wallet_change(op,stale,'rejected','superseded',NULL,NULL,NULL,NULL,NULL)=r;
 -- A fresh request cannot take another person's wallet.
 r:=finance.request_synthetic_wallet_change(owner_id,conflict,'synthetic-a',foreign_wallet);
 BEGIN
  PERFORM finance.review_synthetic_wallet_change(op,conflict,'approved','verified',gen_random_uuid(),owner_id,'synthetic-a',foreign_wallet,expiry);
  RAISE EXCEPTION 'foreign wallet reassigned';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 r:=finance.reconcile_synthetic_topup(op,'synthetic-a','99430000-0000-4000-8000-000000000001',old_wallet,'confirmed','YER',100,2,98);
 ASSERT r->>'personId'='99402' AND r->>'status'='confirmed';
 BEGIN
  PERFORM finance.reconcile_synthetic_topup(op,'synthetic-a','99430000-0000-4000-8000-000000000002',old_wallet,'confirmed','YER',100,2,98);
  RAISE EXCEPTION 'retired wallet accepted new transfer';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 r:=finance.reconcile_synthetic_topup(op,'synthetic-a','99430000-0000-4000-8000-000000000003',new_wallet,'confirmed','YER',100,2,98);
 ASSERT r->>'personId'='99402' AND r->>'status'='confirmed';
END $$;
RESET ROLE;
UPDATE finance.synthetic_wallet_reviewers SET enabled=false WHERE person_id=99401;
SET LOCAL ROLE scope_runtime;
DO $$ BEGIN
 BEGIN
  PERFORM finance.operator_synthetic_wallet_change('99401000-0000-4000-8000-000000000001','99410000-0000-4000-8000-000000000001');
  RAISE EXCEPTION 'revoked reviewer read accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  PERFORM finance.review_synthetic_wallet_change('99401000-0000-4000-8000-000000000001',
    '99410000-0000-4000-8000-000000000001','approved','contact and ownership verified',NULL,NULL,NULL,NULL,NULL);
  RAISE EXCEPTION 'revoked reviewer replay accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
ROLLBACK;
