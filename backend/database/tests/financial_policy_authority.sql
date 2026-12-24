\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (99521),(99522),(99523),(99524);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
  ('99521000-0000-4000-8000-000000000001',99521),
  ('99522000-0000-4000-8000-000000000001',99522),
  ('99523000-0000-4000-8000-000000000001',99523),
  ('99524000-0000-4000-8000-000000000001',99524);
INSERT INTO operators.operators(id,person_id,state)
  VALUES (99521,99521,'active'),(99522,99522,'active'),(99524,99524,'suspended');
INSERT INTO merchants.stores(id,name) VALUES (99521,'Policy A'),(99522,'Policy B');
INSERT INTO finance.store_commission_publishers(person_id,store_id,enabled)
  VALUES (99521,99521,true),(99524,99521,true);
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
  publisher uuid:='99521000-0000-4000-8000-000000000001';
  operator_id uuid:='99522000-0000-4000-8000-000000000001';
  customer uuid:='99523000-0000-4000-8000-000000000001';
  suspended uuid:='99524000-0000-4000-8000-000000000001';
  key1 uuid:='99521000-0000-4000-8000-000000000011';
  key2 uuid:='99521000-0000-4000-8000-000000000012';
  key3 uuid:='99521000-0000-4000-8000-000000000013';
  first jsonb; second jsonb; policies jsonb;
BEGIN
  ASSERT NOT has_table_privilege('finance.store_commission_publishers','SELECT,INSERT,UPDATE,DELETE');
  ASSERT NOT has_table_privilege('finance.store_commission_policy_receipts','SELECT,INSERT,UPDATE,DELETE');
  ASSERT to_regprocedure('finance.set_store_commission(uuid,bigint,integer)') IS NULL;
  ASSERT finance.list_operator_store_commission_policies(customer)='403'::jsonb;
  ASSERT finance.list_operator_store_commission_policies(suspended)='403'::jsonb;
  ASSERT finance.set_store_commission_policy(operator_id,99521,600,0,gen_random_uuid())='403'::jsonb;
  ASSERT finance.set_store_commission_policy(customer,99521,600,0,gen_random_uuid())='403'::jsonb;
  ASSERT finance.set_store_commission_policy(suspended,99521,600,0,gen_random_uuid())='403'::jsonb;
  ASSERT finance.set_store_commission_policy(publisher,99522,600,0,gen_random_uuid())='403'::jsonb;
  ASSERT finance.set_store_commission_policy(publisher,99521,5001,0,gen_random_uuid())='400'::jsonb;
  ASSERT finance.set_store_commission_policy(publisher,99521,500,0,'00000000-0000-0000-0000-000000000000')='400'::jsonb;
  ASSERT finance.set_store_commission_policy(publisher,999999,500,0,gen_random_uuid())='404'::jsonb;
  policies:=finance.list_operator_store_commission_policies(publisher);
  ASSERT EXISTS(SELECT FROM jsonb_array_elements(policies) p
    WHERE p->>'storeId'='99521' AND p->>'canManage'='true' AND p->>'revision'='0');
  ASSERT EXISTS(SELECT FROM jsonb_array_elements(policies) p
    WHERE p->>'storeId'='99522' AND p->>'canManage'='false');
  policies:=finance.list_operator_store_commission_policies(operator_id);
  ASSERT EXISTS(SELECT FROM jsonb_array_elements(policies) p
    WHERE p->>'storeId'='99521' AND p->>'canManage'='false');
  first:=finance.set_store_commission_policy(publisher,99521,500,0,key1);
  ASSERT first->>'revision'='1' AND first->>'commissionBps'='500' AND first->>'canManage'='true';
  ASSERT finance.set_store_commission_policy(publisher,99521,500,0,key1)=first;
  ASSERT finance.set_store_commission_policy(publisher,99521,501,0,key1)='409'::jsonb;
  ASSERT finance.set_store_commission_policy(publisher,99521,501,0,gen_random_uuid())='409'::jsonb;
  second:=finance.set_store_commission_policy(publisher,99521,600,1,key2);
  ASSERT second->>'revision'='2' AND second->>'commissionBps'='600';
  ASSERT finance.set_store_commission_policy(publisher,99521,500,0,key1)=first,
    'replay returns original receipt after later publication';
  ASSERT finance.set_store_commission_policy(publisher,99521,600,2,key3)=second,
    'identical explicit setting does not advance revision';
  BEGIN
    ASSERT finance.set_store_commission_policy(publisher,99521,700,2,gen_random_uuid())->>'revision'='3';
    RAISE EXCEPTION 'rollback test' USING ERRCODE='P9999';
  EXCEPTION WHEN SQLSTATE 'P9999' THEN NULL; END;
  ASSERT EXISTS(SELECT FROM jsonb_array_elements(finance.list_operator_store_commission_policies(publisher)) p
    WHERE p->>'storeId'='99521' AND p->>'revision'='2');
END;
$$;
RESET ROLE;
DO $$
BEGIN
  ASSERT (SELECT count(*)=3 FROM finance.store_commission_policy_receipts WHERE store_id=99521);
  ASSERT (SELECT count(*)=2 FROM finance.store_commission_policy_receipts WHERE store_id=99521 AND changed);
  ASSERT (SELECT commission_bps=600 AND revision=2 FROM finance.store_commissions WHERE store_id=99521);
  ASSERT EXISTS(SELECT FROM finance.store_commission_policy_receipts
    WHERE store_id=99521 AND actor_id=99521 AND previous_bps=500 AND commission_bps=600 AND result_revision=2);
  BEGIN
    UPDATE finance.store_commission_policy_receipts SET commission_bps=700 WHERE store_id=99521;
    ASSERT false, 'receipt must be immutable';
  EXCEPTION WHEN check_violation THEN NULL; END;
  INSERT INTO finance.store_commission_publishers(person_id,store_id,enabled)
    VALUES (99521,99522,true),(99522,99521,true);
END;
$$;
SET LOCAL ROLE scope_runtime;
DO $$
BEGIN
  ASSERT finance.set_store_commission_policy('99521000-0000-4000-8000-000000000001',
    99522,500,0,'99521000-0000-4000-8000-000000000011')='409'::jsonb, 'request cannot move Stores';
  ASSERT finance.set_store_commission_policy('99522000-0000-4000-8000-000000000001',
    99521,500,0,'99521000-0000-4000-8000-000000000011')='409'::jsonb, 'request cannot move actors';
END;
$$;
RESET ROLE;
UPDATE finance.store_commission_publishers SET enabled=false WHERE person_id=99521 AND store_id=99521;
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE publisher uuid:='99521000-0000-4000-8000-000000000001';
BEGIN
  ASSERT finance.set_store_commission_policy(publisher,99521,500,0,
    '99521000-0000-4000-8000-000000000011')='403'::jsonb, 'revoked grant cannot replay';
  ASSERT finance.set_store_commission_policy(publisher,99521,700,2,gen_random_uuid())='403'::jsonb;
  ASSERT EXISTS(SELECT FROM jsonb_array_elements(finance.list_operator_store_commission_policies(publisher)) p
    WHERE p->>'storeId'='99521' AND p->>'canManage'='false' AND p->>'revision'='2');
END;
$$;
RESET ROLE;
UPDATE finance.store_commission_publishers SET enabled=true WHERE person_id=99521 AND store_id=99521;
UPDATE operators.operators SET state='suspended' WHERE person_id=99521;
SET LOCAL ROLE scope_runtime;
DO $$
BEGIN
  ASSERT finance.list_operator_store_commission_policies('99521000-0000-4000-8000-000000000001')='403'::jsonb,
    'suspended Operator cannot read policies';
  ASSERT finance.set_store_commission_policy('99521000-0000-4000-8000-000000000001',99521,500,0,
    '99521000-0000-4000-8000-000000000011')='403'::jsonb, 'suspended Operator cannot replay';
  ASSERT finance.set_store_commission_policy('99521000-0000-4000-8000-000000000001',99521,700,2,
    gen_random_uuid())='403'::jsonb, 'suspended Operator cannot publish';
END;
$$;
RESET ROLE;
DO $$
BEGIN
  ASSERT (SELECT count(*)=3 FROM finance.store_commission_policy_receipts WHERE store_id=99521);
  ASSERT (SELECT commission_bps=600 AND revision=2 FROM finance.store_commissions WHERE store_id=99521);
END;
$$;
ROLLBACK;
