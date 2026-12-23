\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (99201),(99202),(99203);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('99201000-0000-4000-8000-000000000001',99201),
 ('99202000-0000-4000-8000-000000000001',99202),
 ('99203000-0000-4000-8000-000000000001',99203);
INSERT INTO operators.operators(id,person_id,state) VALUES (99201,99201,'active');
INSERT INTO finance.synthetic_customer_wallet_bindings(provider,wallet_ref,person_id) VALUES
 ('synthetic-a','99200000-0000-4000-8000-000000000001',99202),
 ('synthetic-b','99200000-0000-4000-8000-000000000001',99203);
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
 op uuid:='99201000-0000-4000-8000-000000000001';
 cust uuid:='99202000-0000-4000-8000-000000000001';
 other uuid:='99203000-0000-4000-8000-000000000001';
 wallet uuid:='99200000-0000-4000-8000-000000000001';
 ref uuid:='99200000-0000-4000-8000-000000000002';
 r jsonb; saved jsonb;
BEGIN
 ASSERT NOT has_table_privilege(current_user,'finance.synthetic_customer_wallet_bindings','INSERT,UPDATE,DELETE');
 ASSERT NOT has_table_privilege(current_user,'finance.synthetic_topups','INSERT,UPDATE,DELETE');
 ASSERT NOT has_function_privilege(current_user,'finance.credit_customer_wallet(uuid,bigint,uuid,bigint,text)','EXECUTE');
 BEGIN
   PERFORM finance.reconcile_synthetic_topup(other,'synthetic-a',ref,wallet,'confirmed','YER',1500,30,1470);
   RAISE EXCEPTION 'unauthorized accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
   PERFORM finance.reconcile_synthetic_topup(op,'synthetic-a',ref,wallet,'confirmed','YER',1500,30,1500);
   RAISE EXCEPTION 'invalid net accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 r:=finance.reconcile_synthetic_topup(op,'synthetic-a',ref,wallet,'pending','YER',1500,30,1470);
 ASSERT r->>'status'='pending' AND r->'entryId'='null'::jsonb AND r->>'personId'='99202';
 ASSERT finance.customer_synthetic_topup(cust,'synthetic-a',ref)=r;
 ASSERT finance.customer_synthetic_topup(other,'synthetic-a',ref) IS NULL;
 saved:=finance.reconcile_synthetic_topup(op,'synthetic-a',ref,wallet,'confirmed','YER',1500,30,1470);
 ASSERT saved->>'status'='confirmed' AND saved->>'entryId' IS NOT NULL;
 ASSERT finance.reconcile_synthetic_topup(op,'synthetic-a',ref,wallet,'confirmed','YER',1500,30,1470)=saved;
 BEGIN
   PERFORM finance.reconcile_synthetic_topup(op,'synthetic-a',ref,wallet,'failed','YER',1500,30,1470);
   RAISE EXCEPTION 'terminal conflict accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 BEGIN
   PERFORM finance.reconcile_synthetic_topup(op,'synthetic-a',ref,wallet,'confirmed','YER',1600,30,1570);
   RAISE EXCEPTION 'intent mutation accepted';
 EXCEPTION WHEN unique_violation THEN NULL; END;
 ASSERT finance.customer_synthetic_topup(cust,'synthetic-a',ref)=saved;
 ASSERT finance.operator_synthetic_topup(op,'synthetic-a',ref)=saved;
 BEGIN
   PERFORM finance.operator_synthetic_topup(other,'synthetic-a',ref);
   RAISE EXCEPTION 'unauthorized receipt accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
   PERFORM finance.reconcile_synthetic_topup(op,'synthetic-a','99200000-0000-4000-8000-000000000004',
     wallet,'confirmed','YER',9007199254740991,0,9007199254740991);
   RAISE EXCEPTION 'unsafe balance accepted';
 EXCEPTION WHEN numeric_value_out_of_range THEN NULL; END;
 ASSERT finance.customer_synthetic_topup(cust,'synthetic-a','99200000-0000-4000-8000-000000000004') IS NULL;

 r:=finance.reconcile_synthetic_topup(op,'synthetic-b',ref,wallet,'confirmed','YER',20,0,20);
 ASSERT r->>'personId'='99203' AND r->>'entryId' IS NOT NULL;
 ASSERT finance.customer_synthetic_topup(other,'synthetic-b',ref)=r;
 r:=finance.reconcile_synthetic_topup(op,'synthetic-a','99200000-0000-4000-8000-000000000003',
   wallet,'failed','YER',50,1,49);
 ASSERT r->>'status'='failed' AND r->'entryId'='null'::jsonb;
 BEGIN
   PERFORM finance.reconcile_synthetic_topup(op,'synthetic-a','99200000-0000-4000-8000-000000000003',
     wallet,'confirmed','YER',50,1,49);
   RAISE EXCEPTION 'failed transfer credited';
 EXCEPTION WHEN unique_violation THEN NULL; END;
END $$;
RESET ROLE;
DO $$
DECLARE e bigint; total numeric; n bigint;
BEGIN
 SELECT entry_id INTO e FROM finance.synthetic_topups
 WHERE provider='synthetic-a' AND transfer_ref='99200000-0000-4000-8000-000000000002';
 SELECT sum(amount_minor),count(*) INTO total,n FROM finance.postings WHERE entry_id=e;
 ASSERT total=0 AND n=3;
 ASSERT EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
   WHERE p.entry_id=e AND a.owner_type='customer' AND a.owner_id=99202 AND p.amount_minor=1500);
 ASSERT EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
   WHERE p.entry_id=e AND a.owner_type='platform' AND a.account_kind='clearing' AND p.amount_minor=-1470);
 ASSERT EXISTS (SELECT FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
   WHERE p.entry_id=e AND a.owner_type='platform' AND a.account_kind='expense' AND p.amount_minor=-30);
END $$;
UPDATE operators.operators SET state='suspended' WHERE id=99201;
SET LOCAL ROLE scope_runtime;
DO $$ BEGIN
 BEGIN
   PERFORM finance.reconcile_synthetic_topup('99201000-0000-4000-8000-000000000001','synthetic-a',
     '99200000-0000-4000-8000-000000000002','99200000-0000-4000-8000-000000000001','confirmed','YER',1500,30,1470);
   RAISE EXCEPTION 'revoked operator accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
ROLLBACK;
