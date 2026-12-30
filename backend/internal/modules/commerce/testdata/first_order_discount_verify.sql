-- Disposable first-order eligibility integration fixture.
BEGIN;
-- Synthetic fixture in the disposable verification database.
SET session_replication_role=replica;
INSERT INTO identity.people(id) VALUES (926001),(926002),(926003);
INSERT INTO identity.identity_links(provider_subject,person_id)
VALUES ('00000000-0000-4000-8000-000000926001',926001),
 ('00000000-0000-4000-8000-000000926003',926003);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (926002,926002,'active');
INSERT INTO merchants.stores(id,name) VALUES (926002,'Synthetic expiry store');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES (926002,926002);
INSERT INTO merchants.store_drafts(store_id,request_id,original_name,city,address,stage,published_at)
VALUES (926002,'00000000-0000-4000-8000-000000926002','Synthetic expiry store','City','Address','published',now());
INSERT INTO merchants.store_availability(store_id,pickup_enabled,delivery_enabled) VALUES (926002,true,false);
INSERT INTO geography.cities(id,country_code,name,created_by) OVERRIDING SYSTEM VALUE VALUES (926002,'YE','Synthetic threshold checkout city',926002);
INSERT INTO geography.service_areas(id,city_id,name,created_by) OVERRIDING SYSTEM VALUE VALUES (926002,926002,'Synthetic threshold checkout area',926002);
INSERT INTO merchants.store_service_areas(store_id,service_area_id) VALUES (926002,926002);
INSERT INTO promotions.coupons(id,store_id,code,title,discount_type,discount_value,currency) OVERRIDING SYSTEM VALUE
VALUES (926002,926002,'FREE','Synthetic discount','fixed_minor',100,'USD');
INSERT INTO catalog.products(id,title,scope_store_id) OVERRIDING SYSTEM VALUE
VALUES (926003,'Synthetic item',926002);
INSERT INTO catalog.variants(id,product_id,label,gtin) OVERRIDING SYSTEM VALUE
VALUES (926004,926003,'Unit',NULL);
INSERT INTO catalog.store_skus(id,variant_id,store_id)
VALUES ('00000000-0000-4000-8000-000000926005',926004,926002);
INSERT INTO inventory.stock(id,sku_id,unit,available_qty)
VALUES ('00000000-0000-4000-8000-000000926006','00000000-0000-4000-8000-000000926005','unit',10);
INSERT INTO catalog.store_items(id,store_id,request_id,unit,price_minor,currency,sku_id,stock_id)
VALUES (926002,926002,'00000000-0000-4000-8000-000000926007','unit',100,'USD',
 '00000000-0000-4000-8000-000000926005','00000000-0000-4000-8000-000000926006');
INSERT INTO inventory.stock_lots(id,root_stock_id,code,expires_on,unit)
VALUES ('00000000-0000-4000-8000-000000926008','00000000-0000-4000-8000-000000926006','expired',
 timezone('Asia/Aden',clock_timestamp())::date-1,'unit'),
 ('00000000-0000-4000-8000-000000926009','00000000-0000-4000-8000-000000926006','valid',
 timezone('Asia/Aden',clock_timestamp())::date+1,'unit');
INSERT INTO inventory.stock_lot_balances(stock_id,lot_id,quantity)
VALUES ('00000000-0000-4000-8000-000000926006','00000000-0000-4000-8000-000000926008',7),
 ('00000000-0000-4000-8000-000000926006','00000000-0000-4000-8000-000000926009',3);
INSERT INTO identity.identity_links(provider_subject,person_id)
VALUES ('00000000-0000-4000-8000-000000926002',926002);
INSERT INTO operators.operators(id,person_id,state) VALUES (926003,926003,'active');
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (926002,926002);
UPDATE merchants.store_availability SET delivery_enabled=true WHERE store_id=926002;
UPDATE inventory.stock SET available_qty=100 WHERE id='00000000-0000-4000-8000-000000926006';
UPDATE inventory.stock_lot_balances SET quantity=CASE WHEN lot_id='00000000-0000-4000-8000-000000926009' THEN 100 ELSE 0 END
 WHERE stock_id='00000000-0000-4000-8000-000000926006';
SET session_replication_role=origin;

UPDATE promotions.coupons SET first_order_only=true WHERE id=926002;
INSERT INTO promotions.coupons(id,store_id,code,title,discount_type,discount_value,currency,first_order_only)
 OVERRIDING SYSTEM VALUE VALUES
 (926011,926002,'FIRST60','First purchase','fixed_minor',60,'USD',true),
 (926012,926002,'EVERY40','Every purchase','fixed_minor',40,'USD',false);
INSERT INTO promotions.campaigns(id,store_id,coupon_id,title,starts_at,ends_at)
 OVERRIDING SYSTEM VALUE VALUES
 (926011,926002,926011,'First purchase',now()-interval '1 hour',now()+interval '1 day'),
 (926012,926002,926012,'Every purchase',now()-interval '1 hour',now()+interval '1 day');
DO $test$
DECLARE customer uuid:='00000000-0000-4000-8000-000000926001'; req uuid:='00000000-0000-4000-8000-000000926071';
 q jsonb; first_order bigint; repeated bigint; blocked boolean:=false; next_order bigint;
BEGIN
 IF NOT promotions.first_order_eligible(926001,926002,'store')
  OR promotions.first_order_eligible(NULL,926002,'store') THEN RAISE EXCEPTION 'Initial eligibility failed'; END IF;
 IF promotions.validate_store_coupon(926002,'FREE',200,'USD')->>'reason' IS DISTINCT FROM 'not_found'
  OR promotions.customer_coupon_validation(customer,926002,'FREE',200,'USD')->>'firstOrderOnly' IS DISTINCT FROM 'true'
  OR promotions.customer_coupon_validation('00000000-0000-4000-8000-000000926999',926002,'FREE',200,'USD')<>'401'::jsonb
 THEN RAISE EXCEPTION 'Private validation or identity failed'; END IF;
 q:=promotions.public_discount_quote(926002,200,'USD');
 IF q#>>'{discount,code}' IS DISTINCT FROM 'EVERY40' THEN RAISE EXCEPTION 'Anonymous ranking leaked: %',q; END IF;
 q:=promotions.customer_discount_quote(customer,926002,200,'USD');
 IF q#>>'{discount,code}' IS DISTINCT FROM 'FIRST60' THEN RAISE EXCEPTION 'Customer ranking failed: %',q; END IF;
 IF (SELECT first_order_only FROM promotions.public_campaigns WHERE id=926011) IS DISTINCT FROM true
 THEN RAISE EXCEPTION 'Public terms missing'; END IF;
 first_order:=commerce.create_order_with_tender(customer,926002,req,ARRAY[926002::bigint],ARRAY[2],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'FREE','wallet',false);
 IF first_order<=0 OR NOT EXISTS(SELECT FROM promotions.order_redemptions
  WHERE order_id=first_order AND first_order_scope='store') THEN RAISE EXCEPTION 'Claim failed: %',first_order; END IF;
 repeated:=commerce.create_order_with_tender(customer,926002,req,ARRAY[926002::bigint],ARRAY[2],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'FREE','wallet',false);
 IF repeated<>first_order THEN RAISE EXCEPTION 'Replay failed'; END IF;
 IF promotions.first_order_eligible(926001,926002,'store')
  OR NOT promotions.first_order_eligible(926001,926099,'store')
  OR promotions.first_order_eligible(926001,926099,'platform') THEN RAISE EXCEPTION 'Scope isolation failed'; END IF;
 q:=promotions.customer_discount_quote(customer,926002,200,'USD');
 IF q#>>'{discount,code}' IS DISTINCT FROM 'EVERY40' THEN RAISE EXCEPTION 'Fallback failed: %',q; END IF;
 IF promotions.customer_coupon_validation(customer,926002,'FREE',200,'USD')->>'reason' IS DISTINCT FROM 'not_found'
 THEN RAISE EXCEPTION 'Reserved private coupon was visible'; END IF;
 BEGIN
  PERFORM commerce.create_order_with_tender(customer,926002,gen_random_uuid(),ARRAY[926002::bigint],ARRAY[1],
   'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'FREE','wallet',false);
 EXCEPTION WHEN serialization_failure THEN blocked:=true;
 END;
 IF NOT blocked THEN RAISE EXCEPTION 'Competing claim accepted'; END IF;
 -- Simulate the durable cancellation and run the canonical coupon release.
 PERFORM set_config('session_replication_role','replica',true);
 UPDATE commerce.orders SET status='cancelled' WHERE id=first_order;
 PERFORM set_config('session_replication_role','origin',true);
 IF NOT promotions.release_order_coupon(first_order) THEN RAISE EXCEPTION 'Coupon release failed'; END IF;
 IF NOT promotions.first_order_eligible(926001,926002,'store') THEN RAISE EXCEPTION 'Cancellation did not release eligibility'; END IF;
 next_order:=commerce.create_order_with_tender(customer,926002,gen_random_uuid(),ARRAY[926002::bigint],ARRAY[1],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'FREE','wallet',false);
 IF next_order<=0 THEN RAISE EXCEPTION 'Reclaim failed'; END IF;
 PERFORM set_config('session_replication_role','replica',true);
 UPDATE commerce.orders SET status='completed' WHERE id=next_order;
 PERFORM set_config('session_replication_role','origin',true);
 IF promotions.first_order_eligible(926001,926002,'store') THEN RAISE EXCEPTION 'Completed purchase forgotten'; END IF;
END;
$test$;
-- Platform funding uses the same synthetic store and a new Customer.
SET session_replication_role=replica;
INSERT INTO identity.people(id) VALUES (926101);
INSERT INTO identity.identity_links(provider_subject,person_id)
VALUES ('00000000-0000-4000-8000-000000926101',926101);
SET session_replication_role=origin;
DO $test$
DECLARE q jsonb; version uuid:='00000000-0000-4000-8000-000000926091'; campaign bigint; ord bigint; step bigint;
 customer uuid:='00000000-0000-4000-8000-000000926101';
 merchant uuid:='00000000-0000-4000-8000-000000926002';
 operator uuid:='00000000-0000-4000-8000-000000926003';
 req uuid:='00000000-0000-4000-8000-000000926093'; body jsonb; candidate jsonb; expense bigint; merch bigint;
BEGIN
 q:=finance.propose_platform_offer(operator,926002,version,'PLAT80','Platform first','fixed_minor',80,'USD',0,80,now()-interval '1 hour',now()+interval '1 day');
 IF q->>'versionId' IS DISTINCT FROM version::text THEN RAISE EXCEPTION 'proposal failed %',q; END IF;
 campaign:=(q->>'campaignId')::bigint;
 IF finance.propose_platform_offer(operator,926002,version,'PLAT80','Changed','fixed_minor',80,'USD',0,80,now()-interval '1 hour',now()+interval '1 day')<>'409'::jsonb
 THEN RAISE EXCEPTION 'changed proposal replay'; END IF;
 IF finance.consent_platform_offer(customer,926002,version)<>'404'::jsonb
 OR finance.propose_platform_offer(customer,926002,gen_random_uuid(),'BAD','Bad','fixed_minor',1,'USD',0,1,now(),now()+interval '1 day')<>'404'::jsonb
 THEN RAISE EXCEPTION 'unauthorized offer action'; END IF;
 IF promotions.quantity_checkout_quote(customer,926002,200,'USD','[{"itemId":926002,"quantity":2}]',false)#>'{discount}' IS NOT NULL
 AND promotions.quantity_checkout_quote(customer,926002,200,'USD','[{"itemId":926002,"quantity":2}]',false)#>>'{discount,code}'='PLAT80'
 THEN RAISE EXCEPTION 'delivery quote exposed pickup offer'; END IF;
 IF finance.activate_platform_offer(operator,version,'00000000-0000-4000-8000-000000926092',true)<>'409'::jsonb
 THEN RAISE EXCEPTION 'activation without consent'; END IF;
 q:=finance.consent_platform_offer(merchant,926002,version);
 IF q->>'versionId' IS DISTINCT FROM version::text THEN RAISE EXCEPTION 'consent failed %',q; END IF;
 q:=finance.activate_platform_offer(operator,version,'00000000-0000-4000-8000-000000926092',true);
 IF q->>'versionId' IS DISTINCT FROM version::text THEN RAISE EXCEPTION 'activation failed %',q; END IF;
 UPDATE merchants.store_availability SET pickup_enabled=false WHERE store_id=926002;
 IF (SELECT promotions.campaign_available(c,now()) FROM promotions.campaigns c WHERE id=campaign)
 THEN RAISE EXCEPTION 'Pickup-disabled platform offer remained available'; END IF;
 UPDATE merchants.store_availability SET pickup_enabled=true WHERE store_id=926002;
 q:=promotions.quantity_checkout_quote(customer,926002,200,'USD','[{"itemId":926002,"quantity":2}]',true);
 IF q#>>'{discount,code}' IS DISTINCT FROM 'PLAT80' THEN RAISE EXCEPTION 'quote failed %',q; END IF;
 body:=jsonb_build_object('requestId',req,'storeId',926002,'automaticDiscountReview',
  jsonb_build_object('campaignId',campaign,'code','PLAT80','discountMinor',80));
 IF commerce.guard_checkout_attempt(customer,req,body)<>1 THEN RAISE EXCEPTION 'guard failed'; END IF;
 ord:=commerce.create_order_with_tender(customer,926002,req,ARRAY[926002::bigint],ARRAY[2],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'PLAT80','wallet',false);
 IF (SELECT enabled FROM promotions.campaigns WHERE id=campaign) OR (SELECT spent_minor FROM promotions.campaigns WHERE id=campaign)<>80 THEN RAISE EXCEPTION 'budget not exhausted'; END IF;
 IF ord<=0 OR NOT EXISTS(SELECT FROM finance.platform_offer_allocations WHERE order_id=ord AND amount_minor=80)
  OR NOT EXISTS(SELECT FROM promotions.order_redemptions WHERE order_id=ord AND first_order_scope='platform')
 THEN RAISE EXCEPTION 'checkout failed %',ord; END IF;
 PERFORM commerce.close_checkout_attempt(customer,req);
 PERFORM set_config('session_replication_role','replica',true);
 INSERT INTO finance.synthetic_refund_approvers(person_id) VALUES(926003);
 INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
 VALUES('00000000-0000-4000-8000-000000926080',926002,'USD',1250,'order_total','platform','wallet','truncate_minor',
  tstzrange('2020-01-01','2100-01-01','[)'),'synthetic_preview');
 INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
 VALUES('00000000-0000-4000-8000-000000926080',926002,'USD',tstzrange('2020-01-01','2100-01-01','[)'),926003,
  '00000000-0000-4000-8000-000000926080');
 UPDATE finance.order_commission_terms SET source='preview_agreement',
  agreement_version_id='00000000-0000-4000-8000-000000926080',commission_bps=1250 WHERE order_id=ord;
 PERFORM set_config('session_replication_role','origin',true);
 step:=finance.ensure_account('customer',926101,'available','USD');
 UPDATE finance.accounts SET balance_minor=balance_minor+1000 WHERE id=step;
 step:=finance.hold_order_payment_fenced(customer,ord,'00000000-0000-4000-8000-000000926094',1,120,'USD');
 IF step<=0 THEN RAISE EXCEPTION 'hold failed %',step; END IF;
 IF commerce.transition_store_order(merchant,926002,ord,1,'accept')<>2 THEN RAISE EXCEPTION 'accept failed'; END IF;
 IF finance.quote_order_item_removal(ord,ARRAY[926002::bigint]) IS NOT NULL
 THEN RAISE EXCEPTION 'Platform funding allowed unsupported item removal'; END IF;
 IF commerce.transition_store_order(merchant,926002,ord,2,'mark_ready')<>3
 OR commerce.transition_store_order(merchant,926002,ord,3,'complete')<>4 THEN RAISE EXCEPTION 'transition failed'; END IF;
 step:=finance.settle_completed_order(merchant,926002,ord,1250);
 IF step<=0 OR NOT finance.order_settlement_postings_evidence(ord) THEN RAISE EXCEPTION 'settlement failed %',step; END IF;
 SELECT id INTO expense FROM finance.accounts WHERE owner_type='platform' AND owner_id=0 AND account_kind='expense' AND currency='USD';
 SELECT id INTO merch FROM finance.accounts WHERE owner_type='merchant' AND owner_id=926002 AND account_kind='available' AND currency='USD';
 IF (SELECT balance_minor FROM finance.accounts WHERE id=expense)<>-80
 OR (SELECT balance_minor FROM finance.accounts WHERE id=merch)<>185 THEN RAISE EXCEPTION 'settlement allocation failed'; END IF;
 PERFORM commerce.request_after_delivery_review(customer,ord,'wrong_item');
 PERFORM commerce.ack_after_delivery_review(merchant,926002,ord);
 PERFORM commerce.record_return_inspection(merchant,926002,ord,926002,'receive',2,NULL);
 PERFORM commerce.record_return_inspection(merchant,926002,ord,926002,'inspect',NULL,'apparently_intact');
 q:=finance.return_evidence_snapshot(ord,926002);
 IF q IS NULL OR finance.attest_return_coupon_evidence(operator,ord,926002,finance.return_evidence_version(q),true)->>'state'<>'recorded'
 THEN RAISE EXCEPTION 'attestation failed'; END IF;
 candidate:=finance.inspected_wallet_refund_candidate(ord,926002);
 IF candidate->>'amountMinor' IS DISTINCT FROM '120' OR candidate->>'fundingReversalMinor' IS DISTINCT FROM '80' THEN RAISE EXCEPTION 'candidate failed %',candidate; END IF;
 q:=finance.refund_inspected_wallet_order(operator,ord,926002,'00000000-0000-4000-8000-000000926095',
  candidate->>'evidenceVersion','full_return_verified');
 IF jsonb_typeof(q)<>'object' OR q->>'fundingReversalMinor' IS DISTINCT FROM '80' THEN RAISE EXCEPTION 'refund failed %',q; END IF;
 IF (SELECT balance_minor FROM finance.accounts WHERE id=expense)<>0
 OR (SELECT balance_minor FROM finance.accounts WHERE id=merch)<>0
 OR promotions.first_order_eligible(926101,926002,'platform')
 THEN RAISE EXCEPTION 'refund allocation or eligibility failed expense %, merchant %, eligible %',(SELECT balance_minor FROM finance.accounts WHERE id=expense),(SELECT balance_minor FROM finance.accounts WHERE id=merch),promotions.first_order_eligible(926102,926002,'platform'); END IF;
 q:=finance.refund_inspected_wallet_order(operator,ord,926002,'00000000-0000-4000-8000-000000926095',
  candidate->>'evidenceVersion','full_return_verified');
 IF jsonb_typeof(q)<>'object' THEN RAISE EXCEPTION 'refund replay failed %',q; END IF;
END $test$;

-- Partial platform-funded return uses a separate synthetic Customer.
SET session_replication_role=replica;
INSERT INTO identity.people(id) VALUES (926102);
INSERT INTO identity.identity_links(provider_subject,person_id)
VALUES ('00000000-0000-4000-8000-000000926102',926102);
SET session_replication_role=origin;
DO $test$
DECLARE q jsonb; version uuid:='00000000-0000-4000-8000-000000926191'; campaign bigint; ord bigint; step bigint;
 customer uuid:='00000000-0000-4000-8000-000000926102';
 merchant uuid:='00000000-0000-4000-8000-000000926002';
 operator uuid:='00000000-0000-4000-8000-000000926003';
 req uuid:='00000000-0000-4000-8000-000000926193'; body jsonb; candidate jsonb; expense bigint; merch bigint;
BEGIN
 q:=finance.propose_platform_offer(operator,926002,version,'PLAT81','Platform first','fixed_minor',80,'USD',0,80,now()-interval '1 hour',now()+interval '1 day');
 IF q->>'versionId' IS DISTINCT FROM version::text THEN RAISE EXCEPTION 'proposal failed %',q; END IF;
 campaign:=(q->>'campaignId')::bigint;
 IF finance.propose_platform_offer(operator,926002,version,'PLAT81','Changed','fixed_minor',80,'USD',0,80,now()-interval '1 hour',now()+interval '1 day')<>'409'::jsonb
 THEN RAISE EXCEPTION 'changed proposal replay'; END IF;
 IF finance.consent_platform_offer(customer,926002,version)<>'404'::jsonb
 OR finance.propose_platform_offer(customer,926002,gen_random_uuid(),'BAD','Bad','fixed_minor',1,'USD',0,1,now(),now()+interval '1 day')<>'404'::jsonb
 THEN RAISE EXCEPTION 'unauthorized offer action'; END IF;
 IF promotions.quantity_checkout_quote(customer,926002,200,'USD','[{"itemId":926002,"quantity":2}]',false)#>'{discount}' IS NOT NULL
 AND promotions.quantity_checkout_quote(customer,926002,200,'USD','[{"itemId":926002,"quantity":2}]',false)#>>'{discount,code}'='PLAT81'
 THEN RAISE EXCEPTION 'delivery quote exposed pickup offer'; END IF;
 IF finance.activate_platform_offer(operator,version,'00000000-0000-4000-8000-000000926192',true)<>'409'::jsonb
 THEN RAISE EXCEPTION 'activation without consent'; END IF;
 q:=finance.consent_platform_offer(merchant,926002,version);
 IF q->>'versionId' IS DISTINCT FROM version::text THEN RAISE EXCEPTION 'consent failed %',q; END IF;
 q:=finance.activate_platform_offer(operator,version,'00000000-0000-4000-8000-000000926192',true);
 IF q->>'versionId' IS DISTINCT FROM version::text THEN RAISE EXCEPTION 'activation failed %',q; END IF;
 q:=promotions.quantity_checkout_quote(customer,926002,200,'USD','[{"itemId":926002,"quantity":2}]',true);
 IF q#>>'{discount,code}' IS DISTINCT FROM 'PLAT81' THEN RAISE EXCEPTION 'quote failed %',q; END IF;
 body:=jsonb_build_object('requestId',req,'storeId',926002,'automaticDiscountReview',
  jsonb_build_object('campaignId',campaign,'code','PLAT81','discountMinor',80));
 IF commerce.guard_checkout_attempt(customer,req,body)<>1 THEN RAISE EXCEPTION 'guard failed'; END IF;
 ord:=commerce.create_order_with_tender(customer,926002,req,ARRAY[926002::bigint],ARRAY[2],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'PLAT81','wallet',false);
 IF (SELECT enabled FROM promotions.campaigns WHERE id=campaign) OR (SELECT spent_minor FROM promotions.campaigns WHERE id=campaign)<>80 THEN RAISE EXCEPTION 'budget not exhausted'; END IF;
 IF ord<=0 OR NOT EXISTS(SELECT FROM finance.platform_offer_allocations WHERE order_id=ord AND amount_minor=80)
  OR NOT EXISTS(SELECT FROM promotions.order_redemptions WHERE order_id=ord AND first_order_scope='platform')
 THEN RAISE EXCEPTION 'checkout failed %',ord; END IF;
 PERFORM commerce.close_checkout_attempt(customer,req);
 PERFORM set_config('session_replication_role','replica',true);
 INSERT INTO finance.synthetic_refund_approvers(person_id) VALUES(926003) ON CONFLICT DO NOTHING;
 UPDATE finance.order_commission_terms SET source='preview_agreement',
  agreement_version_id='00000000-0000-4000-8000-000000926080',commission_bps=1250 WHERE order_id=ord;
 PERFORM set_config('session_replication_role','origin',true);
 step:=finance.ensure_account('customer',926102,'available','USD');
 UPDATE finance.accounts SET balance_minor=balance_minor+1000 WHERE id=step;
 step:=finance.hold_order_payment_fenced(customer,ord,'00000000-0000-4000-8000-000000926194',1,120,'USD');
 IF step<=0 THEN RAISE EXCEPTION 'hold failed %',step; END IF;
 IF commerce.transition_store_order(merchant,926002,ord,1,'accept')<>2
 OR commerce.transition_store_order(merchant,926002,ord,2,'mark_ready')<>3
 OR commerce.transition_store_order(merchant,926002,ord,3,'complete')<>4 THEN RAISE EXCEPTION 'transition failed'; END IF;
 step:=finance.settle_completed_order(merchant,926002,ord,1250);
 IF step<=0 OR NOT finance.order_settlement_postings_evidence(ord) THEN RAISE EXCEPTION 'settlement failed %',step; END IF;
 SELECT id INTO expense FROM finance.accounts WHERE owner_type='platform' AND owner_id=0 AND account_kind='expense' AND currency='USD';
 SELECT id INTO merch FROM finance.accounts WHERE owner_type='merchant' AND owner_id=926002 AND account_kind='available' AND currency='USD';
 IF (SELECT balance_minor FROM finance.accounts WHERE id=expense)<>-80
 OR (SELECT balance_minor FROM finance.accounts WHERE id=merch)<>185 THEN RAISE EXCEPTION 'settlement allocation failed'; END IF;
 PERFORM commerce.request_after_delivery_review(customer,ord,'wrong_item');
 PERFORM commerce.ack_after_delivery_review(merchant,926002,ord);
 PERFORM commerce.record_return_inspection(merchant,926002,ord,926002,'receive',1,NULL);
 PERFORM commerce.record_return_inspection(merchant,926002,ord,926002,'inspect',NULL,'apparently_intact');
 q:=finance.return_evidence_snapshot(ord,926002);
 IF q IS NULL OR finance.attest_return_coupon_evidence(operator,ord,926002,finance.return_evidence_version(q),true)->>'state'<>'recorded'
 THEN RAISE EXCEPTION 'attestation failed'; END IF;
 candidate:=finance.partial_inspected_wallet_refund_candidate(ord,926002);
 IF candidate->>'amountMinor' IS DISTINCT FROM '60' OR candidate->>'fundingReversalMinor' IS DISTINCT FROM '40' THEN RAISE EXCEPTION 'candidate failed %',candidate; END IF;
 q:=finance.refund_partial_inspected_wallet_order(operator,ord,926002,'00000000-0000-4000-8000-000000926195',
  candidate->>'evidenceVersion','partial_return_verified');
 IF jsonb_typeof(q)<>'object' OR q->>'fundingReversalMinor' IS DISTINCT FROM '40' THEN RAISE EXCEPTION 'refund failed %',q; END IF;
 IF (SELECT balance_minor FROM finance.accounts WHERE id=expense)<>-40
 OR (SELECT balance_minor FROM finance.accounts WHERE id=merch)<>92
 OR promotions.first_order_eligible(926102,926002,'platform')
 THEN RAISE EXCEPTION 'refund allocation or eligibility failed expense %, merchant %, eligible %',(SELECT balance_minor FROM finance.accounts WHERE id=expense),(SELECT balance_minor FROM finance.accounts WHERE id=merch),promotions.first_order_eligible(926102,926002,'platform'); END IF;
 q:=finance.refund_partial_inspected_wallet_order(operator,ord,926002,'00000000-0000-4000-8000-000000926195',
  candidate->>'evidenceVersion','partial_return_verified');
 IF jsonb_typeof(q)<>'object' THEN RAISE EXCEPTION 'refund replay failed %',q; END IF;
END $test$;

ROLLBACK;
