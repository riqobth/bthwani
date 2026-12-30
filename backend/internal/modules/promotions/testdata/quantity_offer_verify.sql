-- Disposable public discount checkout integration fixture.
BEGIN;
-- Synthetic fixture in the disposable verification database.
SET session_replication_role=replica;
INSERT INTO identity.people(id) VALUES (927001),(927002),(927003);
INSERT INTO identity.identity_links(provider_subject,person_id)
VALUES ('00000000-0000-4000-8000-000000927001',927001),
 ('00000000-0000-4000-8000-000000927003',927003);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (927002,927002,'active');
INSERT INTO merchants.stores(id,name) VALUES (927002,'Synthetic expiry store');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES (927002,927002);
INSERT INTO merchants.store_drafts(store_id,request_id,original_name,city,address,stage,published_at)
VALUES (927002,'00000000-0000-4000-8000-000000927002','Synthetic expiry store','City','Address','published',now());
INSERT INTO merchants.store_availability(store_id,pickup_enabled,delivery_enabled) VALUES (927002,true,false);
INSERT INTO geography.cities(id,country_code,name,created_by) OVERRIDING SYSTEM VALUE VALUES (927002,'YE','Synthetic threshold checkout city',927002);
INSERT INTO geography.service_areas(id,city_id,name,created_by) OVERRIDING SYSTEM VALUE VALUES (927002,927002,'Synthetic threshold checkout area',927002);
INSERT INTO merchants.store_service_areas(store_id,service_area_id) VALUES (927002,927002);
INSERT INTO catalog.products(id,title,scope_store_id) OVERRIDING SYSTEM VALUE
VALUES (927003,'Synthetic item',927002);
INSERT INTO catalog.variants(id,product_id,label,gtin) OVERRIDING SYSTEM VALUE
VALUES (927004,927003,'Unit',NULL);
INSERT INTO catalog.store_skus(id,variant_id,store_id)
VALUES ('00000000-0000-4000-8000-000000927005',927004,927002);
INSERT INTO inventory.stock(id,sku_id,unit,available_qty)
VALUES ('00000000-0000-4000-8000-000000927006','00000000-0000-4000-8000-000000927005','unit',10);
INSERT INTO catalog.store_items(id,store_id,request_id,unit,price_minor,currency,sku_id,stock_id)
VALUES (927002,927002,'00000000-0000-4000-8000-000000927007','unit',100,'USD',
 '00000000-0000-4000-8000-000000927005','00000000-0000-4000-8000-000000927006');
INSERT INTO inventory.stock_lots(id,root_stock_id,code,expires_on,unit)
VALUES ('00000000-0000-4000-8000-000000927008','00000000-0000-4000-8000-000000927006','expired',
 timezone('Asia/Aden',clock_timestamp())::date-1,'unit'),
 ('00000000-0000-4000-8000-000000927009','00000000-0000-4000-8000-000000927006','valid',
 timezone('Asia/Aden',clock_timestamp())::date+1,'unit');
INSERT INTO inventory.stock_lot_balances(stock_id,lot_id,quantity)
VALUES ('00000000-0000-4000-8000-000000927006','00000000-0000-4000-8000-000000927008',7),
 ('00000000-0000-4000-8000-000000927006','00000000-0000-4000-8000-000000927009',3);
INSERT INTO identity.identity_links(provider_subject,person_id)
VALUES ('00000000-0000-4000-8000-000000927002',927002);
INSERT INTO operators.operators(id,person_id,state) VALUES (927003,927003,'active');
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (927002,927002);
UPDATE merchants.store_availability SET delivery_enabled=true WHERE store_id=927002;
UPDATE inventory.stock SET available_qty=100 WHERE id='00000000-0000-4000-8000-000000927006';
UPDATE inventory.stock_lot_balances SET quantity=CASE WHEN lot_id='00000000-0000-4000-8000-000000927009' THEN 100 ELSE 0 END
 WHERE stock_id='00000000-0000-4000-8000-000000927006';
SET session_replication_role=origin;


DO $test$
DECLARE merchant uuid:='00000000-0000-4000-8000-000000927002';
 customer uuid:='00000000-0000-4000-8000-000000927001';
 q jsonb; terms jsonb; req uuid; body jsonb; result bigint; rejected boolean; coupon_id bigint; c promotions.coupons;
 lines jsonb; allocation jsonb; review_fingerprint text; step bigint;
BEGIN
 q:=promotions.create_quantity_store_coupon(merchant,927002,'BUY2','Buy two get one',10000,0,NULL,true,NULL,NULL,false,
  2,1,ARRAY[927002::bigint],ARRAY[927002::bigint],NULL,NULL);
 IF q->>'discountType' IS DISTINCT FROM 'buy_x_get_y' OR q#>>'{quantityOffer,buyQuantity}' IS DISTINCT FROM '2'
 THEN RAISE EXCEPTION 'Quantity creation failed: %',q; END IF;
 coupon_id:=(q->>'id')::bigint;
 SELECT * INTO c FROM promotions.coupons WHERE id=coupon_id;
 lines:=promotions.priced_quantity_lines(927002,'[{"itemId":927002,"quantity":3}]',300,'USD');
 IF lines IS NULL THEN RAISE EXCEPTION 'Priced lines unavailable'; END IF;
 allocation:=promotions.quantity_discount(c,lines);
 IF allocation->>'discountMinor' IS DISTINCT FROM '100' OR allocation#>>'{allocations,0,qualifyingQuantity}' IS DISTINCT FROM '2'
  OR allocation#>>'{allocations,0,rewardQuantity}' IS DISTINCT FROM '1' THEN RAISE EXCEPTION 'Allocation failed: %',allocation; END IF;
 IF promotions.validate_store_coupon(927002,'BUY2',300,'USD')->>'reason' IS DISTINCT FROM 'item_context_required'
 THEN RAISE EXCEPTION 'Subtotal-only validation accepted quantity offer'; END IF;
 q:=promotions.quantity_private_quote(NULL,927002,'BUY2',300,'USD','[{"itemId":927002,"quantity":3}]');
 review_fingerprint:=q->>'quantityFingerprint';
 IF q->>'valid' IS DISTINCT FROM 'true' OR review_fingerprint IS NULL OR q->>'discountMinor' IS DISTINCT FROM '100'
 THEN RAISE EXCEPTION 'Private quote failed: %',q; END IF;
 IF promotions.quantity_private_quote(NULL,927002,'BUY2',200,'USD','[{"itemId":927002,"quantity":2}]')->>'reason' IS DISTINCT FROM 'quantity_not_met'
 THEN RAISE EXCEPTION 'Insufficient units accepted'; END IF;
 req:='00000000-0000-4000-8000-000000927061';
 body:=jsonb_build_object('requestId',req,'storeId',927002,'couponCode','BUY2','quantityDiscountFingerprint',repeat('0',64));
 IF commerce.guard_checkout_attempt(customer,req,body)<>1 THEN RAISE EXCEPTION 'Guard failed'; END IF;
 rejected:=false;
 BEGIN
  PERFORM commerce.create_order_with_tender(customer,927002,req,ARRAY[927002::bigint],ARRAY[3],
   'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'BUY2','wallet',false);
 EXCEPTION WHEN serialization_failure THEN rejected:=true; END;
 IF NOT rejected OR EXISTS(SELECT FROM commerce.orders WHERE request_id=req) THEN RAISE EXCEPTION 'Changed review accepted'; END IF;
 PERFORM commerce.close_checkout_attempt(customer,req);
 req:='00000000-0000-4000-8000-000000927062';
 body:=jsonb_build_object('requestId',req,'storeId',927002,'couponCode','BUY2','quantityDiscountFingerprint',review_fingerprint);
 IF commerce.guard_checkout_attempt(customer,req,body)<>1 THEN RAISE EXCEPTION 'Guard failed'; END IF;
 result:=commerce.create_order_with_tender(customer,927002,req,ARRAY[927002::bigint],ARRAY[3],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'BUY2','wallet',false);
 IF result<=0 OR NOT EXISTS(SELECT FROM commerce.orders WHERE id=result AND total_minor=200)
  OR NOT EXISTS(SELECT FROM promotions.order_quantity_allocations WHERE order_id=result AND fingerprint=review_fingerprint)
  OR finance.return_captured_coupon_snapshot(result) IS NULL
 THEN RAISE EXCEPTION 'Quantity checkout or captured evidence failed: %',result; END IF;
 IF promotions.order_item_removal_economics(result,200) IS NOT NULL THEN RAISE EXCEPTION 'Unsupported repricing accepted'; END IF;
 PERFORM commerce.close_checkout_attempt(customer,req);
 q:=promotions.create_quantity_store_coupon(merchant,927002,'PUBLICBUY','Public quantity',5000,0,NULL,true,NULL,NULL,false,
  1,1,ARRAY[927002::bigint],ARRAY[927002::bigint],NULL,NULL);
 coupon_id:=(q->>'id')::bigint;
 q:=promotions.create_campaign(merchant,927002,coupon_id,'Public quantity',now()-interval '1 hour',now()+interval '1 day',false);
 IF q IS NULL THEN RAISE EXCEPTION 'Campaign creation failed'; END IF;
 q:=promotions.quantity_public_quote(NULL,927002,200,'USD','[{"itemId":927002,"quantity":2}]');
 review_fingerprint:=q#>>'{discount,quantityFingerprint}';
 IF q#>>'{discount,code}' IS DISTINCT FROM 'PUBLICBUY' OR q#>>'{discount,discountMinor}' IS DISTINCT FROM '50'
  OR review_fingerprint IS NULL THEN RAISE EXCEPTION 'Public quantity ranking failed: %',q; END IF;
 req:='00000000-0000-4000-8000-000000927063';
 body:=jsonb_build_object('requestId',req,'storeId',927002,'quantityDiscountFingerprint',review_fingerprint,
  'automaticDiscountReview',jsonb_build_object('campaignId',q#>'{discount,campaignId}','code','PUBLICBUY','discountMinor',50));
 IF commerce.guard_checkout_attempt(customer,req,body)<>1 THEN RAISE EXCEPTION 'Public guard failed'; END IF;
 result:=commerce.create_order_with_tender(customer,927002,req,ARRAY[927002::bigint],ARRAY[2],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,'PUBLICBUY','wallet',false);
 IF result<=0 OR NOT EXISTS(SELECT FROM commerce.orders WHERE id=result AND total_minor=150)
  OR NOT EXISTS(SELECT FROM promotions.order_quantity_allocations a WHERE a.order_id=result AND a.fingerprint=review_fingerprint)
 THEN RAISE EXCEPTION 'Public quantity checkout failed'; END IF;
 -- Settle the public order and return one unit. Reward units are returned first.
 PERFORM set_config('session_replication_role','replica',true);
 INSERT INTO finance.synthetic_refund_approvers(person_id) VALUES(927003);
 INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
 VALUES('00000000-0000-4000-8000-000000927080',927002,'USD',1250,'order_total','platform','wallet','truncate_minor',
  tstzrange('2020-01-01','2100-01-01','[)'),'synthetic_preview');
 INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
 VALUES('00000000-0000-4000-8000-000000927080',927002,'USD',tstzrange('2020-01-01','2100-01-01','[)'),927003,
  '00000000-0000-4000-8000-000000927080');
 PERFORM set_config('session_replication_role','origin',true);
 step:=finance.ensure_account('customer',927001,'available','USD');
 UPDATE finance.accounts SET balance_minor=balance_minor+1000 WHERE id=step;
 step:=finance.hold_order_payment_fenced(customer,result,'00000000-0000-4000-8000-000000927081',1,150,'USD');
 IF step<=0 THEN RAISE EXCEPTION 'Quantity hold failed: %',step; END IF;
 step:=commerce.transition_store_order(merchant,927002,result,1,'accept');
 IF step<>2 THEN RAISE EXCEPTION 'Quantity accept failed: %',step; END IF;
 step:=commerce.transition_store_order(merchant,927002,result,2,'mark_ready');
 IF step<>3 THEN RAISE EXCEPTION 'Quantity ready failed: %',step; END IF;
 step:=commerce.transition_store_order(merchant,927002,result,3,'complete');
 IF step<>4 THEN RAISE EXCEPTION 'Quantity complete failed: %',step; END IF;
 PERFORM set_config('session_replication_role','replica',true);
 UPDATE finance.order_commission_terms SET source='preview_agreement',
  agreement_version_id='00000000-0000-4000-8000-000000927080',commission_bps=1250 WHERE order_id=result;
 PERFORM set_config('session_replication_role','origin',true);
 IF finance.settle_completed_order(merchant,927002,result,1250)<=0 THEN RAISE EXCEPTION 'Settlement failed'; END IF;
 PERFORM commerce.request_after_delivery_review(customer,result,'wrong_item');
 PERFORM commerce.ack_after_delivery_review(merchant,927002,result);
 PERFORM commerce.record_return_inspection(merchant,927002,result,927002,'receive',1,NULL);
 PERFORM commerce.record_return_inspection(merchant,927002,result,927002,'inspect',NULL,'apparently_intact');
 q:=finance.return_evidence_snapshot(result,927002);
 IF q IS NULL OR finance.attest_return_coupon_evidence('00000000-0000-4000-8000-000000927003',result,927002,
  finance.return_evidence_version(q),true)->>'state' IS DISTINCT FROM 'recorded' THEN RAISE EXCEPTION 'Attestation failed'; END IF;
 q:=finance.partial_inspected_wallet_refund_candidate(result,927002);
 IF q->>'amountMinor' IS DISTINCT FROM '50' OR q->>'fee' IS DISTINCT FROM '6' THEN
  RAISE EXCEPTION 'Captured reward refund allocation failed: %',q; END IF;
 SET CONSTRAINTS ALL IMMEDIATE;

END;
$test$;
ROLLBACK;
