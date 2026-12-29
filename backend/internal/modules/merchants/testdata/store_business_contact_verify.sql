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
DECLARE owner_subject uuid:='00000000-0000-4000-8000-000000928002';
 customer uuid:='00000000-0000-4000-8000-000000928001';
 outsider uuid:='00000000-0000-4000-8000-000000928004';
 request1 uuid:='00000000-0000-4000-8000-000000928071';
 request2 uuid:='00000000-0000-4000-8000-000000928072';
 request3 uuid:='00000000-0000-4000-8000-000000928073';
 order_request uuid:='00000000-0000-4000-8000-000000928074';
 r jsonb; first jsonb; result bigint; new_delivery bigint; new_pickup bigint; replay bigint;
 measured_order bigint; measured_replay bigint; measured_denied bigint; stock_before bigint; orders_before bigint;
 central jsonb:='{"name":"Synthetic expiry store","city":"City","address":"Address"}';
BEGIN
 r:=merchants.owner_store_business_contact(owner_subject,928002);
 IF r->>'revision' IS DISTINCT FROM '0' OR r->>'contactOnly' IS DISTINCT FROM 'false'
  OR r->'phone' IS DISTINCT FROM 'null'::jsonb OR r->'whatsapp' IS DISTINCT FROM 'null'::jsonb
  OR merchants.owner_store_business_contact(outsider,928002) <> '404'::jsonb
  OR merchants.public_store_business_contact(928099) IS NOT NULL
 THEN RAISE EXCEPTION 'Default contact or authorization failed: %',r; END IF;
 IF merchants.set_store_business_contact(outsider,928002,request1,0,true,'+967771234567',NULL) <> '404'::jsonb
  OR merchants.set_store_business_contact(owner_subject,928002,request1,0,true,'0771234567',NULL) <> '400'::jsonb
  OR merchants.set_store_business_contact(owner_subject,928002,request1,0,true,NULL,'+0') <> '400'::jsonb
 THEN RAISE EXCEPTION 'Invalid or unauthorized contact accepted'; END IF;
 result:=commerce.create_order_with_tender(customer,928002,order_request,ARRAY[928002::bigint],ARRAY[1],
  'delivery',928002,'Address','Recipient','store',NULL,NULL,NULL,'wallet',false);
 IF result<=0 THEN RAISE EXCEPTION 'Original order failed: %',result; END IF;
 first:=merchants.set_store_business_contact(owner_subject,928002,request1,0,true,'+967771234567','+967781234567');
 IF first->>'revision' IS DISTINCT FROM '1' OR first->>'phone' IS DISTINCT FROM '+967771234567'
  OR merchants.public_store_business_contact(928002) IS DISTINCT FROM
    '{"contactOnly":true,"phone":"+967771234567","whatsapp":"+967781234567"}'::jsonb
 THEN RAISE EXCEPTION 'Public contact publication failed: %',first; END IF;
 new_delivery:=commerce.create_order_with_tender(customer,928002,gen_random_uuid(),ARRAY[928002::bigint],ARRAY[1],
  'delivery',928002,'Address','Recipient','store',NULL,NULL,NULL,'wallet',false);
 new_pickup:=commerce.create_order_with_tender(customer,928002,gen_random_uuid(),ARRAY[928002::bigint],ARRAY[1],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false);
 replay:=commerce.create_order_with_tender(customer,928002,order_request,ARRAY[928002::bigint],ARRAY[1],
  'delivery',928002,'Address','Recipient','store',NULL,NULL,NULL,'wallet',false);
 IF new_delivery<>-6 OR new_pickup<>-6 OR replay<>result
 THEN RAISE EXCEPTION 'Contact-only gate or replay failed: delivery %, pickup %, replay %, original %',
  new_delivery,new_pickup,replay,result; END IF;
 r:=merchants.set_store_business_contact(owner_subject,928002,request2,1,false,NULL,'+967781234567');
 IF r->>'revision' IS DISTINCT FROM '2' OR merchants.public_store_business_contact(928002) IS DISTINCT FROM
   '{"contactOnly":false,"phone":null,"whatsapp":"+967781234567"}'::jsonb
  OR merchants.set_store_business_contact(owner_subject,928002,request1,0,true,'+967771234567','+967781234567') IS DISTINCT FROM first
  OR merchants.set_store_business_contact(owner_subject,928002,request1,0,false,NULL,NULL) <> '409'::jsonb
  OR merchants.set_store_business_contact(owner_subject,928002,request3,0,false,NULL,NULL) <> '409'::jsonb
 THEN RAISE EXCEPTION 'Contact revocation or replay failed: %',r; END IF;
 -- Convert the synthetic offer to measured stock, then verify the separate
 -- measured checkout path observes the same contact-only gate and replay.
 PERFORM set_config('session_replication_role','replica',true);
 UPDATE inventory.stock SET unit='غ',available_qty=10000
  WHERE id='00000000-0000-4000-8000-000000928006';
 UPDATE inventory.stock_lot_balances SET quantity=CASE
  WHEN lot_id='00000000-0000-4000-8000-000000928009' THEN 10000 ELSE 0 END
  WHERE stock_id='00000000-0000-4000-8000-000000928006';
 UPDATE catalog.store_items SET unit='غ' WHERE id=928002;
 INSERT INTO inventory.variable_sale_units(stock_id,kind,basis_base)
  VALUES ('00000000-0000-4000-8000-000000928006','mass',1000);
 INSERT INTO catalog.variable_offer_terms(item_id) VALUES (928002);
 PERFORM set_config('session_replication_role','origin',true);
 measured_order:=commerce.create_measured_pickup_order(customer,928002,
  '00000000-0000-4000-8000-000000928075',928002,'mass',1000,1,100,'USD',NULL,NULL,central);
 IF measured_order IS NULL OR measured_order<=0 THEN RAISE EXCEPTION 'Measured order setup failed: %',measured_order; END IF;
 r:=merchants.set_store_business_contact(owner_subject,928002,
  '00000000-0000-4000-8000-000000928076',2,true,NULL,NULL);
 IF r->>'revision' IS DISTINCT FROM '3' THEN RAISE EXCEPTION 'Contact-only setup failed: %',r; END IF;
 SELECT available_qty INTO stock_before FROM inventory.stock WHERE id='00000000-0000-4000-8000-000000928006';
 SELECT count(*) INTO orders_before FROM commerce.orders WHERE store_id=928002;
 measured_denied:=commerce.create_measured_pickup_order(customer,928002,
  '00000000-0000-4000-8000-000000928077',928002,'mass',1000,1,100,'USD',NULL,NULL,central);
 measured_replay:=commerce.create_measured_pickup_order(customer,928002,
  '00000000-0000-4000-8000-000000928075',928002,'mass',1000,1,100,'USD',NULL,NULL,central);
 IF measured_denied IS DISTINCT FROM -6 OR measured_replay IS DISTINCT FROM measured_order
  OR (SELECT available_qty FROM inventory.stock WHERE id='00000000-0000-4000-8000-000000928006') IS DISTINCT FROM stock_before
  OR (SELECT count(*) FROM commerce.orders WHERE store_id=928002) IS DISTINCT FROM orders_before
 THEN RAISE EXCEPTION 'Measured contact-only denial or replay failed: %, %',measured_denied,measured_replay; END IF;
 -- A draft must never expose business details even if a setting exists.
 UPDATE merchants.store_drafts SET stage='draft',published_at=NULL WHERE store_id=928002;
 IF merchants.public_store_business_contact(928002) IS NOT NULL
 THEN RAISE EXCEPTION 'Unpublished Store exposed contact'; END IF;
 UPDATE identity.store_access_grants SET revoked_at=now() WHERE person_id=928002 AND store_id=928002;
 IF merchants.owner_store_business_contact(owner_subject,928002) <> '404'::jsonb
  OR merchants.set_store_business_contact(owner_subject,928002,request3,2,false,NULL,NULL) <> '404'::jsonb
 THEN RAISE EXCEPTION 'Revoked owner retained access'; END IF;
 BEGIN
  UPDATE merchants.store_business_contact_versions SET phone=NULL WHERE store_id=928002 AND revision=1;
  RAISE EXCEPTION 'Contact history was mutable';
 EXCEPTION WHEN check_violation THEN NULL; END;
END $test$;
ROLLBACK;
