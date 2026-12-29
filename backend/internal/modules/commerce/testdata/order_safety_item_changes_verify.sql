-- Synthetic checkout fixture. All changes roll back.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.people(id) VALUES (902001),(902002),(902003);
INSERT INTO identity.identity_links(provider_subject,person_id)
VALUES ('00000000-0000-4000-8000-000000902001',902001),
 ('00000000-0000-4000-8000-000000902003',902003);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (902002,902002,'active');
INSERT INTO merchants.stores(id,name) VALUES (902002,'Synthetic expiry store');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES (902002,902002);
INSERT INTO merchants.store_drafts(store_id,request_id,original_name,city,address,stage,published_at)
VALUES (902002,'00000000-0000-4000-8000-000000902002','Synthetic expiry store','City','Address','published',now());
INSERT INTO merchants.store_availability(store_id,pickup_enabled,delivery_enabled) VALUES (902002,true,false);
INSERT INTO geography.cities(id,country_code,name,created_by) OVERRIDING SYSTEM VALUE VALUES (902002,'YE','Synthetic city',902002);
INSERT INTO geography.service_areas(id,city_id,name,created_by) OVERRIDING SYSTEM VALUE VALUES (902002,902002,'Synthetic area',902002);
INSERT INTO merchants.store_service_areas(store_id,service_area_id) VALUES (902002,902002);
INSERT INTO promotions.coupons(id,store_id,code,title,discount_type,discount_value,currency) OVERRIDING SYSTEM VALUE
VALUES (902002,902002,'FREE','Synthetic discount','fixed_minor',100,'USD');
INSERT INTO catalog.products(id,title,scope_store_id) OVERRIDING SYSTEM VALUE
VALUES (902003,'Synthetic item',902002);
INSERT INTO catalog.variants(id,product_id,label,gtin) OVERRIDING SYSTEM VALUE
VALUES (902004,902003,'Unit','04006381333931');
INSERT INTO catalog.store_skus(id,variant_id,store_id)
VALUES ('00000000-0000-4000-8000-000000902005',902004,902002);
INSERT INTO inventory.stock(id,sku_id,unit,available_qty)
VALUES ('00000000-0000-4000-8000-000000902006','00000000-0000-4000-8000-000000902005','unit',10);
INSERT INTO catalog.store_items(id,store_id,request_id,unit,price_minor,currency,sku_id,stock_id)
VALUES (902002,902002,'00000000-0000-4000-8000-000000902007','unit',100,'USD',
 '00000000-0000-4000-8000-000000902005','00000000-0000-4000-8000-000000902006');
INSERT INTO inventory.stock_lots(id,root_stock_id,code,expires_on,unit)
VALUES ('00000000-0000-4000-8000-000000902008','00000000-0000-4000-8000-000000902006','expired',
 timezone('Asia/Aden',clock_timestamp())::date-1,'unit'),
 ('00000000-0000-4000-8000-000000902009','00000000-0000-4000-8000-000000902006','valid',
 timezone('Asia/Aden',clock_timestamp())::date+1,'unit');
INSERT INTO inventory.stock_lot_balances(stock_id,lot_id,quantity)
VALUES ('00000000-0000-4000-8000-000000902006','00000000-0000-4000-8000-000000902008',7),
 ('00000000-0000-4000-8000-000000902006','00000000-0000-4000-8000-000000902009',3);
INSERT INTO identity.identity_links(provider_subject,person_id)
 VALUES('00000000-0000-4000-8000-000000902002',902002);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(902002,902002);
INSERT INTO catalog.products(id,title,scope_store_id) OVERRIDING SYSTEM VALUE VALUES(902024,'Synthetic second item',902002);
INSERT INTO catalog.variants(id,product_id,label,gtin) OVERRIDING SYSTEM VALUE VALUES(902025,902024,'Unit','04006381333948');
INSERT INTO catalog.store_skus(id,variant_id,store_id) VALUES('00000000-0000-4000-8000-000000902025',902025,902002);
INSERT INTO inventory.stock(id,sku_id,unit,available_qty) VALUES
 ('00000000-0000-4000-8000-000000902026','00000000-0000-4000-8000-000000902025','unit',100);
INSERT INTO catalog.store_items(id,store_id,request_id,unit,price_minor,currency,sku_id,stock_id)
 VALUES(902024,902002,'00000000-0000-4000-8000-000000902027','unit',200,'USD',
 '00000000-0000-4000-8000-000000902025','00000000-0000-4000-8000-000000902026');
UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date+2
 WHERE root_stock_id='00000000-0000-4000-8000-000000902006';
UPDATE inventory.stock SET available_qty=100 WHERE id='00000000-0000-4000-8000-000000902006';
UPDATE inventory.stock_lot_balances SET quantity=CASE WHEN lot_id='00000000-0000-4000-8000-000000902009' THEN 93 ELSE 7 END
 WHERE stock_id='00000000-0000-4000-8000-000000902006';
SET LOCAL session_replication_role=origin;
INSERT INTO operators.operators(id,person_id,state) VALUES(902003,902003,'active');
DO $test$
DECLARE
 customer uuid:='00000000-0000-4000-8000-000000902001';
 merchant uuid:='00000000-0000-4000-8000-000000902002';
 operator_id uuid:='00000000-0000-4000-8000-000000902003';
 proposal uuid:=gen_random_uuid(); decision uuid:=gen_random_uuid(); synthetic uuid:=gen_random_uuid();
 fresh uuid:=gen_random_uuid();
 target bigint; account_id bigint; rev bigint; result jsonb; held bigint; money bigint; journals bigint;
BEGIN
 result:=commerce.publish_cancellation_policy(operator_id,gen_random_uuid(),0,true,true,true,true);
 IF result->>'version' IS NULL THEN RAISE EXCEPTION 'Policy setup failed %',result; END IF;
 account_id:=finance.ensure_account('customer',902001,'available','USD');
 UPDATE finance.accounts SET balance_minor=balance_minor+2000 WHERE id=account_id;
 target:=commerce.create_order_with_tender(customer,902002,gen_random_uuid(),
  ARRAY[902002::bigint,902024::bigint],ARRAY[2,1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false);
 IF target<=0 THEN RAISE EXCEPTION 'Checkout failed %',target; END IF;
 held:=finance.hold_order_payment_fenced(customer,target,gen_random_uuid(),1,400,'USD');
 IF held<=0 OR commerce.transition_store_order(merchant,902002,target,1,'accept')<>2
 THEN RAISE EXCEPTION 'Acceptance failed'; END IF;
 result:=commerce.propose_order_item_removal(merchant,902002,target,2,proposal,ARRAY[902024::bigint],'Unavailable');
 IF result->>'state' IS DISTINCT FROM 'pending' THEN RAISE EXCEPTION 'Proposal failed %',result; END IF;
 result:=commerce.command_order_safety(operator_id,target,0,gen_random_uuid(),'hold','Review');
 IF result->>'version' IS DISTINCT FROM '1' THEN RAISE EXCEPTION 'Hold failed %',result; END IF;
 SELECT revision INTO rev FROM commerce.orders WHERE id=target;
 SELECT balance_minor INTO money FROM finance.accounts WHERE id=account_id;
 SELECT count(*) INTO journals FROM finance.journal_entries;
 BEGIN
  PERFORM commerce.propose_order_item_removal(merchant,902002,target,rev,gen_random_uuid(),ARRAY[902024::bigint],'Unavailable');
  RAISE EXCEPTION 'Proposal bypassed safety hold';
 EXCEPTION WHEN SQLSTATE 'BS002' THEN NULL; END;
 -- A synthetic current-revision proposal exercises the acceptance path independently
 -- of the normal revision fence, which makes pre-hold proposals stale.
 PERFORM set_config('session_replication_role','replica',true);
 INSERT INTO commerce.order_item_removal_proposals(id,order_id,expected_revision,merchant_person_id,item_ids,reason,quote)
  SELECT synthetic,order_id,rev,merchant_person_id,item_ids,reason,jsonb_set(quote,'{currentRevision}',to_jsonb(rev))
  FROM commerce.order_item_removal_proposals WHERE id=proposal;
 PERFORM set_config('session_replication_role','origin',true);
 BEGIN
  PERFORM commerce.decide_order_item_removal(customer,target,synthetic,rev,decision,true);
  RAISE EXCEPTION 'Accepted decision bypassed safety hold';
 EXCEPTION WHEN SQLSTATE 'BS002' THEN NULL; END;
 -- A rejection is allowed without applying stock or financial adjustments.
 result:=commerce.decide_order_item_removal(customer,target,synthetic,rev,decision,false);
 IF result->>'state' IS DISTINCT FROM 'rejected'
  OR commerce.decide_order_item_removal(customer,target,synthetic,rev,decision,false) IS DISTINCT FROM result
 THEN RAISE EXCEPTION 'Rejection or replay failed %',result; END IF;
 -- Expire the allocated lot and leave a tracked replacement available.
 UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date+2
  WHERE id='00000000-0000-4000-8000-000000902009';
 UPDATE inventory.stock_lots SET expires_on=timezone('Asia/Aden',clock_timestamp())::date-1
  WHERE id='00000000-0000-4000-8000-000000902008';
 BEGIN
  PERFORM commerce.transition_store_order(merchant,902002,target,rev,'replace_expired_lots');
  RAISE EXCEPTION 'Replacement bypassed safety hold';
 EXCEPTION WHEN SQLSTATE 'BS002' THEN NULL; END;
 IF (SELECT revision FROM commerce.orders WHERE id=target)<>rev
  OR (SELECT balance_minor FROM finance.accounts WHERE id=account_id)<>money
  OR (SELECT count(*) FROM finance.journal_entries)<>journals
  OR EXISTS(SELECT FROM inventory.expired_hold_replacements WHERE order_id=target)
  OR EXISTS(SELECT FROM commerce.order_item_removal_decisions WHERE proposal_id=proposal)
  OR EXISTS(SELECT FROM finance.order_item_adjustments WHERE order_id=target)
 THEN RAISE EXCEPTION 'Held changes were not rolled back'; END IF;
 result:=support.resolve_order_safety(operator_id,(SELECT id FROM commerce.order_safety_commands WHERE order_id=target),
  gen_random_uuid(),'Reviewed');
 IF result->>'state' IS DISTINCT FROM 'resolved' THEN RAISE EXCEPTION 'Review failed %',result; END IF;
 result:=commerce.command_order_safety(operator_id,target,1,gen_random_uuid(),'release','Clear');
 IF result->>'version' IS DISTINCT FROM '2' THEN RAISE EXCEPTION 'Release failed %',result; END IF;
 SELECT revision INTO rev FROM commerce.orders WHERE id=target;
 held:=commerce.transition_store_order(merchant,902002,target,rev,'replace_expired_lots');
 IF held<>rev+1 OR NOT EXISTS(SELECT FROM inventory.expired_hold_replacements WHERE order_id=target)
 THEN RAISE EXCEPTION 'Replacement after release failed'; END IF;
 SELECT revision INTO rev FROM commerce.orders WHERE id=target;
 result:=commerce.propose_order_item_removal(merchant,902002,target,rev,fresh,ARRAY[902024::bigint],'Unavailable');
 IF result->>'state' IS DISTINCT FROM 'pending' THEN RAISE EXCEPTION 'Proposal after release failed %',result; END IF;
 result:=commerce.decide_order_item_removal(customer,target,fresh,rev,gen_random_uuid(),true);
 IF result->>'state' IS DISTINCT FROM 'accepted'
  OR (SELECT count(*) FROM commerce.effective_order_items WHERE order_id=target)<>1
 THEN RAISE EXCEPTION 'Acceptance after release failed %',result; END IF;
 -- Cancellation remains available during a separate hold.
 result:=commerce.command_order_safety(operator_id,target,2,gen_random_uuid(),'hold','Review again');
 IF result->>'version' IS DISTINCT FROM '3' THEN RAISE EXCEPTION 'Second hold failed %',result; END IF;
 SELECT revision INTO rev FROM commerce.orders WHERE id=target;
 IF commerce.cancel_customer_order(customer,target,rev)<=0 THEN RAISE EXCEPTION 'Cancellation blocked'; END IF;
END $test$;
ROLLBACK;
