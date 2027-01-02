-- Disposable checkout threshold integration fixture.
BEGIN;
-- Synthetic fixture in the disposable verification database.
SET session_replication_role=replica;
INSERT INTO identity.people(id) VALUES (928001),(928002),(928003);
INSERT INTO identity.identity_links(provider_subject,person_id)
VALUES ('00000000-0000-4000-8000-000000928001',928001),
 ('00000000-0000-4000-8000-000000928003',928003);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (928002,928002,'active');
INSERT INTO merchants.stores(id,name) VALUES (928002,'Synthetic expiry store');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES (928002,928002);
INSERT INTO merchants.store_drafts(store_id,request_id,original_name,city,address,stage,published_at)
VALUES (928002,'00000000-0000-4000-8000-000000928002','Synthetic expiry store','City','Address','published',now());
INSERT INTO merchants.store_availability(store_id,pickup_enabled,delivery_enabled) VALUES (928002,true,false);
INSERT INTO geography.cities(id,country_code,name,created_by) OVERRIDING SYSTEM VALUE VALUES (928002,'YE','Synthetic threshold checkout city',928002);
INSERT INTO geography.service_areas(id,city_id,name,created_by) OVERRIDING SYSTEM VALUE VALUES (928002,928002,'Synthetic threshold checkout area',928002);
INSERT INTO merchants.store_service_areas(store_id,service_area_id) VALUES (928002,928002);
INSERT INTO promotions.coupons(id,store_id,code,title,discount_type,discount_value,currency) OVERRIDING SYSTEM VALUE
VALUES (928002,928002,'FREE','Synthetic discount','fixed_minor',100,'USD');
INSERT INTO catalog.products(id,title,scope_store_id) OVERRIDING SYSTEM VALUE
VALUES (928003,'Synthetic item',928002);
INSERT INTO catalog.variants(id,product_id,label,gtin) OVERRIDING SYSTEM VALUE
VALUES (928004,928003,'Unit',NULL);
INSERT INTO catalog.store_skus(id,variant_id,store_id)
VALUES ('00000000-0000-4000-8000-000000928005',928004,928002);
INSERT INTO inventory.stock(id,sku_id,unit,available_qty)
VALUES ('00000000-0000-4000-8000-000000928006','00000000-0000-4000-8000-000000928005','unit',10);
INSERT INTO catalog.store_items(id,store_id,request_id,unit,price_minor,currency,sku_id,stock_id)
VALUES (928002,928002,'00000000-0000-4000-8000-000000928007','unit',100,'USD',
 '00000000-0000-4000-8000-000000928005','00000000-0000-4000-8000-000000928006');
INSERT INTO inventory.stock_lots(id,root_stock_id,code,expires_on,unit)
VALUES ('00000000-0000-4000-8000-000000928008','00000000-0000-4000-8000-000000928006','expired',
 timezone('Asia/Aden',clock_timestamp())::date-1,'unit'),
 ('00000000-0000-4000-8000-000000928009','00000000-0000-4000-8000-000000928006','valid',
 timezone('Asia/Aden',clock_timestamp())::date+1,'unit');
INSERT INTO inventory.stock_lot_balances(stock_id,lot_id,quantity)
VALUES ('00000000-0000-4000-8000-000000928006','00000000-0000-4000-8000-000000928008',7),
 ('00000000-0000-4000-8000-000000928006','00000000-0000-4000-8000-000000928009',3);
INSERT INTO identity.identity_links(provider_subject,person_id)
VALUES ('00000000-0000-4000-8000-000000928002',928002);
INSERT INTO operators.operators(id,person_id,state) VALUES (928003,928003,'active');
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (928002,928002);
UPDATE merchants.store_availability SET delivery_enabled=true WHERE store_id=928002;
UPDATE inventory.stock SET available_qty=100 WHERE id='00000000-0000-4000-8000-000000928006';
UPDATE inventory.stock_lot_balances SET quantity=CASE WHEN lot_id='00000000-0000-4000-8000-000000928009' THEN 100 ELSE 0 END
 WHERE stock_id='00000000-0000-4000-8000-000000928006';
SET session_replication_role=origin;

DO $test$
DECLARE customer uuid:='00000000-0000-4000-8000-000000928001';
 chosen_mode text; req uuid:='00000000-0000-4000-8000-000000928085'; body jsonb; result bigint; replay bigint;
 central jsonb:='{"name":"Synthetic expiry store","city":"City","address":"Address"}';
BEGIN
 PERFORM set_config('session_replication_role','replica',true);
 UPDATE inventory.stock SET unit='غ',available_qty=10000 WHERE id='00000000-0000-4000-8000-000000928006';
 UPDATE inventory.stock_lot_balances SET quantity=CASE WHEN lot_id='00000000-0000-4000-8000-000000928009' THEN 10000 ELSE 0 END
  WHERE stock_id='00000000-0000-4000-8000-000000928006';
 UPDATE catalog.store_items SET unit='غ' WHERE id=928002;
 INSERT INTO inventory.variable_sale_units(stock_id,kind,basis_base) VALUES('00000000-0000-4000-8000-000000928006','mass',1000);
 INSERT INTO catalog.variable_offer_terms(item_id) VALUES(928002);
 UPDATE promotions.coupons SET first_order_only=true WHERE id=928002;
 INSERT INTO promotions.campaigns(id,store_id,coupon_id,title,starts_at,ends_at)
  OVERRIDING SYSTEM VALUE VALUES(928011,928002,928002,'Measured public',now()-interval '1 hour',now()+interval '1 day');
 PERFORM set_config('session_replication_role','origin',true);
 body:=jsonb_build_object('requestId',req,'storeId',928002,'handoverMethod','pickup','centralPickup',central,
  'automaticDiscountReview',jsonb_build_object('campaignId',928011,'code','FREE','discountMinor',100),
  'items',jsonb_build_array(jsonb_build_object('itemId',928002,'quantity',1,
    'expected',jsonb_build_object('title','Synthetic item · Unit','unit','1000 غ','priceMinor',100,'currency','USD'),
    'measuredQuantity',jsonb_build_object('kind','mass','baseUnit',inventory.measured_base_unit('mass'),
     'requestedBase',1000,'basisBase',1000,'rateMinor',100,'currency','USD','offerRevision','1','amountMinor',100))));
 IF commerce.save_checkout_attempt(customer,req,body)<>1 THEN RAISE EXCEPTION 'Measured review failed'; END IF;
 result:=commerce.create_measured_pickup_order(customer,928002,req,928002,'mass',1000,1,100,'USD',NULL,NULL,central);
 IF result<=0 OR NOT EXISTS(SELECT FROM commerce.orders WHERE id=result AND total_minor=0)
  OR NOT EXISTS(SELECT FROM promotions.order_redemptions WHERE order_id=result AND campaign_id=928011 AND discount_minor=100 AND first_order_scope='store')
 THEN RAISE EXCEPTION 'Measured public discount failed: %',result; END IF;
 UPDATE promotions.campaigns SET enabled=false WHERE id=928011;
 replay:=commerce.create_measured_pickup_order(customer,928002,req,928002,'mass',1000,1,100,'USD',NULL,NULL,central);
 IF replay<>result THEN RAISE EXCEPTION 'Measured replay failed: %',replay; END IF;
 PERFORM commerce.close_checkout_attempt(customer,req);
 -- Choice agreements require an explicit wallet selection even for pickup.
 INSERT INTO finance.store_agreement_versions(id,store_id,currency,commission_bps,commission_basis,
   collector,payment_mode,rounding,effective,scope)
 VALUES('00000000-0000-4000-8000-000000928090',928002,'USD',500,'order_total','store',
   'choice','truncate_minor',tstzrange('2020-01-01','2100-01-01','[)'),'synthetic_preview');
 IF finance.consent_merchant_agreement_version('00000000-0000-4000-8000-000000928002',928002,
   '00000000-0000-4000-8000-000000928090') IS NULL THEN RAISE EXCEPTION 'Consent failed'; END IF;
 INSERT INTO finance.agreement_reviews(version_id,consenting_person_id,reviewer_person_id,evidence_ref)
 VALUES('00000000-0000-4000-8000-000000928090',928002,928003,gen_random_uuid());
 INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
 SELECT id,store_id,currency,effective,928003,gen_random_uuid() FROM finance.store_agreement_versions
 WHERE id='00000000-0000-4000-8000-000000928090';
 req:='00000000-0000-4000-8000-000000928091';
 body:=(body-'automaticDiscountReview')||jsonb_build_object('requestId',req);
 IF commerce.save_checkout_attempt(customer,req,body)<>1 THEN RAISE EXCEPTION 'Review failed'; END IF;
 replay:=commerce.create_measured_pickup_order(customer,928002,req,928002,'mass',1000,1,100,'USD',NULL,NULL,central);
 IF replay<>-3 OR commerce.customer_order_request(customer,req)>0
 THEN RAISE EXCEPTION 'Omitted measured choice accepted: %',replay; END IF;
 PERFORM commerce.close_checkout_attempt(customer,req);
 req:='00000000-0000-4000-8000-000000928092';
 body:=body||jsonb_build_object('requestId',req,'paymentMode','wallet');
 IF commerce.save_checkout_attempt(customer,req,body)<>1 THEN RAISE EXCEPTION 'Wallet review failed'; END IF;
 replay:=commerce.create_measured_pickup_order(customer,928002,req,928002,'mass',1000,1,100,'USD',NULL,NULL,central);
 IF replay<=0 THEN RAISE EXCEPTION 'Explicit measured wallet rejected: %',replay; END IF;
 IF commerce.create_measured_pickup_order(customer,928002,req,928002,'mass',1000,1,100,'USD',NULL,NULL,central)<>replay
 THEN RAISE EXCEPTION 'Measured wallet replay changed'; END IF;

 PERFORM commerce.close_checkout_attempt(customer,req);
 FOREACH chosen_mode IN ARRAY ARRAY['cash','mixed'] LOOP
  req:=gen_random_uuid();
  body:=(body-'walletMinor')||jsonb_build_object('requestId',req,'paymentMode',chosen_mode,'riskConfirmed',true);
  IF chosen_mode='mixed' THEN body:=body||jsonb_build_object('walletMinor',40); END IF;
  IF commerce.save_checkout_attempt(customer,req,body)<>1 THEN RAISE EXCEPTION 'Review % failed',chosen_mode; END IF;
  result:=commerce.create_measured_pickup_order(customer,928002,req,928002,'mass',1000,1,100,'USD',NULL,NULL,central);
  IF result<=0 OR NOT EXISTS(SELECT FROM finance.order_tenders WHERE order_id=result AND order_tenders.mode=chosen_mode)
  THEN RAISE EXCEPTION 'Measured % failed: %',chosen_mode,result; END IF;
  IF chosen_mode='mixed' AND NOT EXISTS(SELECT FROM finance.order_tender_splits WHERE order_id=result AND wallet_minor=40 AND cash_minor=60)
  THEN RAISE EXCEPTION 'Measured split failed'; END IF;
  IF commerce.create_measured_pickup_order(customer,928002,req,928002,'mass',1000,1,100,'USD',NULL,NULL,central)<>result
  THEN RAISE EXCEPTION 'Measured % replay failed',chosen_mode; END IF;
  PERFORM commerce.close_checkout_attempt(customer,req);
 END LOOP;

END $test$;
ROLLBACK;
