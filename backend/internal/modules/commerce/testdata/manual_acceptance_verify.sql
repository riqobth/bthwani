-- Use the synthetic checkout fixture. All changes roll back.
BEGIN;
INSERT INTO identity.identity_links(provider_subject,person_id)
 VALUES('00000000-0000-4000-8000-000000902002',902002);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(902002,902002);
DO $test$
DECLARE
 owner_id uuid:='00000000-0000-4000-8000-000000902002';
 customer uuid:='00000000-0000-4000-8000-000000902001';
 other_id uuid:='00000000-0000-4000-8000-000000902003';
 order_id bigint; zero_id bigint; held bigint; account_id bigint;
BEGIN
 order_id:=commerce.create_order_with_tender(customer,902002,'00000000-0000-4000-8000-000000981001',
  ARRAY[902002::bigint],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false);
 IF order_id<=0 THEN RAISE EXCEPTION 'Checkout failed: %',order_id; END IF;
 IF commerce.store_order_acceptance_ready(owner_id,902002,order_id)
  OR commerce.store_order_acceptance_ready(other_id,902002,order_id)
  OR commerce.transition_store_order(owner_id,902002,order_id,1,'accept')<>-1
  OR commerce.transition_store_order(other_id,902002,order_id,1,'accept')<>0
 THEN RAISE EXCEPTION 'Unpaid or unauthorized acceptance'; END IF;
 account_id:=finance.ensure_account('customer',902001,'available','USD');
 UPDATE finance.accounts SET balance_minor=balance_minor+1000 WHERE id=account_id;
 held:=finance.hold_order_payment_fenced(customer,order_id,'00000000-0000-4000-8000-000000981002',1,100,'USD');
 IF held<=0 THEN RAISE EXCEPTION 'Wallet hold failed: %',held; END IF;
 UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date-1
  WHERE id='00000000-0000-4000-8000-000000902009';
 IF commerce.store_order_acceptance_ready(owner_id,902002,order_id)
  OR commerce.transition_store_order(owner_id,902002,order_id,1,'accept')<>-1
 THEN RAISE EXCEPTION 'Expired stock accepted'; END IF;
 UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date+1
  WHERE id='00000000-0000-4000-8000-000000902009';
 IF NOT commerce.store_order_acceptance_ready(owner_id,902002,order_id)
  OR commerce.store_order_acceptance_ready(other_id,902002,order_id)
  OR commerce.transition_store_order(owner_id,902002,order_id,1,'accept')<>2
 THEN RAISE EXCEPTION 'Paid acceptance or access failed'; END IF;
 IF commerce.transition_store_order(owner_id,902002,order_id,1,'accept')<>2
  OR commerce.transition_store_order(owner_id,902002,order_id,3,'accept')<>-1
  OR commerce.store_order_acceptance_ready(owner_id,902002,order_id)
 THEN RAISE EXCEPTION 'Acceptance replay or revision failed'; END IF;
 zero_id:=commerce.create_order_with_tender(customer,902002,'00000000-0000-4000-8000-000000981003',
  ARRAY[902002::bigint],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'FREE','wallet',false);
 IF zero_id<=0 OR NOT commerce.store_order_acceptance_ready(owner_id,902002,zero_id)
  OR commerce.transition_store_order(owner_id,902002,zero_id,1,'accept')<>2
 THEN RAISE EXCEPTION 'Zero-total pickup acceptance failed'; END IF;
END;
$test$;
ROLLBACK;

-- Exercise captured cash and mixed terms through checkout and the wallet hold.
BEGIN;
INSERT INTO identity.identity_links(provider_subject,person_id)
 VALUES('00000000-0000-4000-8000-000000902002',902002);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(902002,902002);
UPDATE merchants.store_availability SET delivery_enabled=true,platform_delivery_enabled=true WHERE store_id=902002;
INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
 VALUES('00000000-0000-4000-8000-000000981010',902002,'USD',500,'order_total','platform','cash','truncate_minor',
 tstzrange(now()-interval '1 hour',now()+interval '1 hour','[)'),'synthetic_preview'),
 ('00000000-0000-4000-8000-000000981011',902002,'USD',500,'order_total','platform','mixed','truncate_minor',
 tstzrange(now()-interval '1 hour',now()+interval '1 hour','[)'),'synthetic_preview');
INSERT INTO finance.agreement_consents(version_id,person_id,evidence_ref)
 VALUES('00000000-0000-4000-8000-000000981010',902002,'00000000-0000-4000-8000-000000981016'),
 ('00000000-0000-4000-8000-000000981011',902002,'00000000-0000-4000-8000-000000981017');
INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
 VALUES('00000000-0000-4000-8000-000000981010',902002,900101,'00000000-0000-4000-8000-000000981018'),
 ('00000000-0000-4000-8000-000000981011',902002,900101,'00000000-0000-4000-8000-000000981019');
INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
 VALUES('00000000-0000-4000-8000-000000981010',902002,'USD',tstzrange(now()-interval '1 hour',now()+interval '1 hour','[)'),
  900101,'00000000-0000-4000-8000-000000981012');
DO $test$
DECLARE
 customer uuid:='00000000-0000-4000-8000-000000902001';
 owner_id uuid:='00000000-0000-4000-8000-000000902002';
 cash_order bigint; mixed_order bigint; held bigint; account_id bigint;
BEGIN
 cash_order:=commerce.create_order_with_tender(customer,902002,'00000000-0000-4000-8000-000000981013',
  ARRAY[902002::bigint],ARRAY[1],'delivery',902002,'Address','Recipient','bthwani',NULL,NULL,NULL,'cash',true);
 IF cash_order<=0 OR NOT commerce.store_order_acceptance_ready(owner_id,902002,cash_order)
  OR commerce.transition_store_order(owner_id,902002,cash_order,1,'accept')<>2
 THEN RAISE EXCEPTION 'Cash acceptance failed: %',cash_order; END IF;
 -- The immutable activation is replaced only in this disposable fixture.
 PERFORM set_config('session_replication_role','replica',true);
 UPDATE finance.agreement_activations SET version_id='00000000-0000-4000-8000-000000981011'
  WHERE store_id=902002 AND currency='USD';
 PERFORM set_config('session_replication_role','origin',true);
 mixed_order:=commerce.create_order_with_mixed_tender(customer,902002,'00000000-0000-4000-8000-000000981014',
  ARRAY[902002::bigint],ARRAY[1],'delivery',902002,'Address','Recipient','bthwani',NULL,NULL,NULL,true,NULL,NULL,NULL,40);
 IF mixed_order<=0 OR commerce.store_order_acceptance_ready(owner_id,902002,mixed_order)
  OR commerce.transition_store_order(owner_id,902002,mixed_order,1,'accept')<>-1
 THEN RAISE EXCEPTION 'Unfunded mixed order accepted: %',mixed_order; END IF;
 account_id:=finance.ensure_account('customer',902001,'available','USD');
 UPDATE finance.accounts SET balance_minor=balance_minor+1000 WHERE id=account_id;
 held:=finance.hold_order_payment_fenced(customer,mixed_order,'00000000-0000-4000-8000-000000981015',1,100,'USD');
 IF held<=0 OR NOT commerce.store_order_acceptance_ready(owner_id,902002,mixed_order)
  OR commerce.transition_store_order(owner_id,902002,mixed_order,1,'accept')<>2
 THEN RAISE EXCEPTION 'Funded mixed order not accepted: %',held; END IF;
END;
$test$;
ROLLBACK;
