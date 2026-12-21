\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES(95101),(95102);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('95101000-0000-4000-8000-000000000001',95101),('95102000-0000-4000-8000-000000000001',95102);
INSERT INTO operators.operators(id,person_id,state) VALUES(95101,95101,'active');
DO $$
DECLARE op uuid:='95101000-0000-4000-8000-000000000001'; other uuid:='95102000-0000-4000-8000-000000000001';
 a bigint; b bigint; foreign_account bigint; entry bigint; result jsonb;
BEGIN
 a:=finance.ensure_account('platform',0,'clearing','YER');
 b:=finance.ensure_account('customer',95102,'available','YER');
 foreign_account:=finance.ensure_account('platform',0,'clearing','USD');
 entry:=finance.next_entry('reconcile-fixture','topup',95102,'YER',10);
 ASSERT finance.operator_entry_reconciliation(other,entry) IS NULL;
 ASSERT finance.operator_entry_reconciliation(op,entry)->>'status'='missing_postings';
 INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,a,-10),(entry,b,9);
 result:=finance.operator_entry_reconciliation(op,entry);
 ASSERT result->>'status'='unbalanced' AND result->>'debitMinor'='10' AND result->>'creditMinor'='9';
 INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,b,1);
 ASSERT finance.operator_entry_reconciliation(op,entry)->>'status'='balanced';
 INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,foreign_account,1);
 result:=finance.operator_entry_reconciliation(op,entry);
 ASSERT result->>'status'='currency_mismatch' AND result->>'currencyMismatchCount'='1';
 ASSERT result->>'debitMinor'='10' AND result->>'creditMinor'='10';
END $$;
SET LOCAL ROLE scope_runtime;
DO $$ BEGIN
 ASSERT has_function_privilege('scope_runtime','finance.operator_entry_reconciliation(uuid,bigint)','EXECUTE');
 ASSERT NOT has_table_privilege('scope_runtime','finance.postings','INSERT,UPDATE,DELETE');
END $$;
ROLLBACK;
