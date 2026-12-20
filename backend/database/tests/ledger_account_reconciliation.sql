\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (95001),(95002),(95003);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('95001000-0000-4000-8000-000000000001',95001),
 ('95002000-0000-4000-8000-000000000001',95002);
INSERT INTO operators.operators(id,person_id,state) VALUES (95001,95001,'active');
DO $$
DECLARE
 op uuid:='95001000-0000-4000-8000-000000000001';
 outsider uuid:='95002000-0000-4000-8000-000000000001';
 account bigint; entry bigint; result jsonb; before_rows jsonb;
BEGIN
 account:=finance.ensure_account('customer',95002,'available','YER');
 result:=finance.operator_account_reconciliation(op,account);
 ASSERT result->>'status'='matched' AND result->>'postedMinor'='0';
 ASSERT finance.operator_account_reconciliation(outsider,account) IS NULL;
 ASSERT finance.operator_account_reconciliation(op,9007199254740991) IS NULL;
 entry:=finance.next_entry('fixture_reconciliation_1','topup',95002,'YER',9007199254740991);
 INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,account,9007199254740991);
 entry:=finance.next_entry('fixture_reconciliation_2','topup',95002,'YER',9007199254740991);
 INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,account,9007199254740991);
 UPDATE finance.accounts SET balance_minor=1 WHERE id=account;
 SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) INTO before_rows FROM finance.postings p WHERE account_id=account;
 result:=finance.operator_account_reconciliation(op,account);
 ASSERT result->>'status'='balance_mismatch' AND result->>'postedMinor'='18014398509481982'
   AND result->>'differenceMinor'='-18014398509481981';
 ASSERT (SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id) FROM finance.postings p WHERE account_id=account)=before_rows;
 ASSERT (SELECT balance_minor FROM finance.accounts WHERE id=account)=1;
 entry:=finance.next_entry('fixture_reconciliation_3','topup',95002,'USD',10);
 INSERT INTO finance.postings(entry_id,account_id,amount_minor) VALUES(entry,account,10);
 result:=finance.operator_account_reconciliation(op,account);
 ASSERT result->>'status'='currency_mismatch' AND result->>'currencyMismatchCount'='1'
   AND result->>'postedMinor'='18014398509481982';
 UPDATE operators.operators SET state='suspended' WHERE id=95001;
 ASSERT finance.operator_account_reconciliation(op,account) IS NULL;
END;
$$;
SET LOCAL ROLE scope_runtime;
DO $$
BEGIN
 ASSERT has_function_privilege('finance.operator_account_reconciliation(uuid,bigint)','EXECUTE');
 ASSERT NOT has_table_privilege('finance.postings','SELECT,INSERT,UPDATE,DELETE');
 ASSERT NOT has_table_privilege('finance.accounts','INSERT,UPDATE,DELETE');
END;
$$;
ROLLBACK;
