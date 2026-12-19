\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;

INSERT INTO identity.people(id) VALUES (91901),(91902),(91903),(91904);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('91901000-0000-4000-8000-000000000001',91901), -- customer
 ('91902000-0000-4000-8000-000000000001',91902), -- merchant
 ('91903000-0000-4000-8000-000000000001',91903), -- captain
 ('91904000-0000-4000-8000-000000000001',91904); -- operator

INSERT INTO merchants.merchants(id,person_id,state) VALUES (91902,91902,'active');
INSERT INTO operators.operators(id,person_id,state) VALUES (91904,91904,'active');
INSERT INTO fulfillment.captains(person_id,active) VALUES (91903,true);

DO $$
DECLARE
 cust_sub uuid:='91901000-0000-4000-8000-000000000001';
 merch_sub uuid:='91902000-0000-4000-8000-000000000001';
 capt_sub uuid:='91903000-0000-4000-8000-000000000001';
 op_sub uuid:='91904000-0000-4000-8000-000000000001';
 store_id bigint;
 ord_cod bigint:=9190101;
 ord_open bigint:=9190102;
 ord_wallet bigint:=9190103;
 collect_key uuid:='91903000-0000-4000-8000-0000000000aa';
 other_key uuid:='91903000-0000-4000-8000-0000000000bb';
 handover_key uuid:='91904000-0000-4000-8000-0000000000cc';
 handover_key2 uuid:='91904000-0000-4000-8000-0000000000dd';
 res jsonb;
 retry_res jsonb;
 summary jsonb;
 op_list jsonb;
 settled jsonb;
 entry_sum bigint;
 escrow_bal bigint;
BEGIN
 store_id:=merchants.create_draft(merch_sub,'91902000-0000-4000-8000-000000000002','متجر عهدة COD');
 PERFORM merchants.save_draft(merch_sub,store_id,1,'متجر عهدة COD','صنعاء','شارع','سوبر','submitted');
 PERFORM merchants.review_submission(op_sub,store_id,2,'publish','');

 -- Three synthetic orders owned by customer 91901 on store_id
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,revision) VALUES
  (ord_cod,'91901000-0000-4000-8000-000000000101',91901,store_id,'completed','YER',2500,5),
  (ord_open,'91901000-0000-4000-8000-000000000102',91901,store_id,'ready','YER',1800,3),
  (ord_wallet,'91901000-0000-4000-8000-000000000103',91901,store_id,'completed','YER',3200,5);

 -- Deliveries assigned to captain 91903 (ord_open not yet delivered)
 INSERT INTO fulfillment.deliveries(order_id,captain_id,stage,handoff_code) VALUES
  (ord_cod,91903,'delivered',NULL),
  (ord_open,91903,'picked_up','deadbeef'),
  (ord_wallet,91903,'delivered',NULL);

 -- Wallet-paid hold entry for ord_wallet (must block COD collection)
 INSERT INTO finance.journal_entries(id,idempotency_key,reference_type,reference_id,currency,amount_minor) VALUES
  (91909001,'order_hold:91901000-0000-4000-8000-000000000999','order_hold',ord_wallet,'YER',3200);

 EXECUTE 'SET LOCAL ROLE scope_runtime';

 -- Non-captain cannot read or collect
 ASSERT finance.list_captain_cod_custody(cust_sub)='404'::jsonb;
 ASSERT finance.record_cod_collection(cust_sub,ord_cod,collect_key)='404'::jsonb;

 -- Non-operator cannot list or settle handover
 ASSERT finance.list_operator_cod_custody(capt_sub)='403'::jsonb;
 ASSERT finance.settle_cod_handover(capt_sub,ord_cod,handover_key)='403'::jsonb;

 -- Summary before collection shows only ord_cod as pending (not ord_open, not ord_wallet)
 summary:=finance.list_captain_cod_custody(capt_sub);
 ASSERT jsonb_array_length(summary->'balances')=0;
 ASSERT jsonb_array_length(summary->'pendingOrders')=1;
 ASSERT (summary->'pendingOrders'->0->>'orderId')::bigint=ord_cod;
 ASSERT jsonb_array_length(summary->'records')=0;

 -- Reject non-delivered order and wallet-paid order
 ASSERT finance.record_cod_collection(capt_sub,ord_open,other_key)='409'::jsonb;
 ASSERT finance.record_cod_collection(capt_sub,ord_wallet,other_key)='409'::jsonb;

 -- Explicit COD collection succeeds
 res:=finance.record_cod_collection(capt_sub,ord_cod,collect_key);
 ASSERT (res->>'orderId')::bigint=ord_cod;
 ASSERT (res->>'captainPersonId')::bigint=91903;
 ASSERT (res->>'amountMinor')::bigint=2500;
 ASSERT res->>'status'='collected';
 ASSERT res->'handoverEntryId'='null'::jsonb;

 -- Idempotent retry with same requestId returns exact same receipt
 retry_res:=finance.record_cod_collection(capt_sub,ord_cod,collect_key);
 ASSERT retry_res=res;

 -- Reusing collect_key for a different order conflicts
 ASSERT finance.record_cod_collection(capt_sub,ord_open,collect_key)='409'::jsonb;

 -- Second collection attempt with a new key conflicts
 ASSERT finance.record_cod_collection(capt_sub,ord_cod,other_key)='409'::jsonb;

 -- Captain summary now shows balance 2500, zero pending, one collected record
 summary:=finance.list_captain_cod_custody(capt_sub);
 ASSERT (summary->'balances'->0->>'balanceMinor')::bigint=2500;
 ASSERT jsonb_array_length(summary->'pendingOrders')=0;
 ASSERT jsonb_array_length(summary->'records')=1;

 -- Operator sees the open collected record
 op_list:=finance.list_operator_cod_custody(op_sub);
 ASSERT jsonb_array_length(op_list)>=1;
 ASSERT (op_list->0->>'orderId')::bigint=ord_cod;
 ASSERT op_list->0->>'status'='collected';

 -- Handover settlement succeeds
 settled:=finance.settle_cod_handover(op_sub,ord_cod,handover_key);
 ASSERT settled->>'status'='handed_over';
 ASSERT (settled->>'handoverEntryId')::bigint>0;

 -- Idempotent handover retry returns exact same receipt
 ASSERT finance.settle_cod_handover(op_sub,ord_cod,handover_key)=settled;

 -- Re-handover with different key conflicts
 ASSERT finance.settle_cod_handover(op_sub,ord_cod,handover_key2)='409'::jsonb;

 -- Captain balance returns to zero after handover
 summary:=finance.list_captain_cod_custody(capt_sub);
 ASSERT jsonb_array_length(summary->'balances')=0;

 RESET ROLE;

 -- Verify zero-sum postings for both collect and handover entries
 SELECT coalesce(sum(amount_minor), -1) INTO entry_sum
 FROM finance.postings
 WHERE entry_id=(res->>'collectEntryId')::bigint;
 ASSERT entry_sum=0;

 SELECT coalesce(sum(amount_minor), -1) INTO entry_sum
 FROM finance.postings
 WHERE entry_id=(settled->>'handoverEntryId')::bigint;
 ASSERT entry_sum=0;

 SELECT balance_minor INTO escrow_bal
 FROM finance.accounts
 WHERE owner_type='captain' AND owner_id=91903 AND account_kind='escrow' AND currency='YER';
 ASSERT escrow_bal=0;
END $$;

ROLLBACK;
