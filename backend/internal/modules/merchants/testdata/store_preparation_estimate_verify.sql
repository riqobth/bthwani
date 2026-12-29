-- Disposable checkout threshold integration fixture.
BEGIN;
-- Synthetic fixture in the disposable verification database.
SET session_replication_role=replica;
INSERT INTO identity.people(id) VALUES (929001),(929002),(929003);
INSERT INTO identity.identity_links(provider_subject,person_id)
VALUES ('00000000-0000-4000-8000-000000929001',929001),
 ('00000000-0000-4000-8000-000000929003',929003);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (929002,929002,'active');
INSERT INTO merchants.stores(id,name) VALUES (929002,'Synthetic expiry store');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES (929002,929002);
INSERT INTO merchants.store_drafts(store_id,request_id,original_name,city,address,stage,published_at)
VALUES (929002,'00000000-0000-4000-8000-000000929002','Synthetic expiry store','City','Address','published',now());
INSERT INTO merchants.store_availability(store_id,pickup_enabled,delivery_enabled) VALUES (929002,true,false);
INSERT INTO geography.cities(id,country_code,name,created_by) OVERRIDING SYSTEM VALUE VALUES (929002,'YE','Synthetic threshold checkout city',929002);
INSERT INTO geography.service_areas(id,city_id,name,created_by) OVERRIDING SYSTEM VALUE VALUES (929002,929002,'Synthetic threshold checkout area',929002);
INSERT INTO merchants.store_service_areas(store_id,service_area_id) VALUES (929002,929002);
INSERT INTO promotions.coupons(id,store_id,code,title,discount_type,discount_value,currency) OVERRIDING SYSTEM VALUE
VALUES (929002,929002,'FREE','Synthetic discount','fixed_minor',100,'USD');
INSERT INTO catalog.products(id,title,scope_store_id) OVERRIDING SYSTEM VALUE
VALUES (929003,'Synthetic item',929002);
INSERT INTO catalog.variants(id,product_id,label,gtin) OVERRIDING SYSTEM VALUE
VALUES (929004,929003,'Unit',NULL);
INSERT INTO catalog.store_skus(id,variant_id,store_id)
VALUES ('00000000-0000-4000-8000-000000929005',929004,929002);
INSERT INTO inventory.stock(id,sku_id,unit,available_qty)
VALUES ('00000000-0000-4000-8000-000000929006','00000000-0000-4000-8000-000000929005','unit',10);
INSERT INTO catalog.store_items(id,store_id,request_id,unit,price_minor,currency,sku_id,stock_id)
VALUES (929002,929002,'00000000-0000-4000-8000-000000929007','unit',100,'USD',
 '00000000-0000-4000-8000-000000929005','00000000-0000-4000-8000-000000929006');
INSERT INTO inventory.stock_lots(id,root_stock_id,code,expires_on,unit)
VALUES ('00000000-0000-4000-8000-000000929008','00000000-0000-4000-8000-000000929006','expired',
 timezone('Asia/Aden',clock_timestamp())::date-1,'unit'),
 ('00000000-0000-4000-8000-000000929009','00000000-0000-4000-8000-000000929006','valid',
 timezone('Asia/Aden',clock_timestamp())::date+1,'unit');
INSERT INTO inventory.stock_lot_balances(stock_id,lot_id,quantity)
VALUES ('00000000-0000-4000-8000-000000929006','00000000-0000-4000-8000-000000929008',7),
 ('00000000-0000-4000-8000-000000929006','00000000-0000-4000-8000-000000929009',3);
INSERT INTO identity.identity_links(provider_subject,person_id)
VALUES ('00000000-0000-4000-8000-000000929002',929002);
INSERT INTO operators.operators(id,person_id,state) VALUES (929003,929003,'active');
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (929002,929002);
UPDATE merchants.store_availability SET delivery_enabled=true WHERE store_id=929002;
UPDATE inventory.stock SET available_qty=100 WHERE id='00000000-0000-4000-8000-000000929006';
UPDATE inventory.stock_lot_balances SET quantity=CASE WHEN lot_id='00000000-0000-4000-8000-000000929009' THEN 100 ELSE 0 END
 WHERE stock_id='00000000-0000-4000-8000-000000929006';
INSERT INTO identity.people(id) VALUES (929004),(929005),(929006);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000929004',929004),
 ('00000000-0000-4000-8000-000000929005',929005),
 ('00000000-0000-4000-8000-000000929006',929006);

SET session_replication_role=origin;

-- Issue and accept finite grants through the same commands used by the API.
DO $staff$
DECLARE owner_subject uuid:='00000000-0000-4000-8000-000000929002';
 operator_subject uuid:='00000000-0000-4000-8000-000000929003';
 person bigint; recipient uuid; code text; invitation uuid; result jsonb; policy jsonb;
BEGIN
 policy:=identity.staff_read(operator_subject,'operator-policy',NULL);
 IF (policy->>'version')::bigint=0 THEN
  result:=identity.staff_request(operator_subject,'publish',NULL,NULL,jsonb_build_object(
   'requestId',gen_random_uuid(),'expectedVersion',0,'roles',jsonb_build_array('manager','orders','catalog'),
   'maximumInvitationSeconds',600,'maximumAccessSeconds',3600));
  IF result->>'version'<>'1' THEN RAISE EXCEPTION 'Staff policy fixture failed: %',result; END IF;
 END IF;
 FOR person IN 929004..929006 LOOP
  recipient:=('00000000-0000-4000-8000-000000'||person)::uuid;
  invitation:=('00000000-0000-4000-8000-000000'||(person+30))::uuid;
  code:=encode(sha256(convert_to(invitation::text,'UTF8')),'hex');
  result:=identity.staff_request(owner_subject,'issue',929002,NULL,jsonb_build_object(
   'requestId',invitation,'tokenHash',code,'role',CASE person WHEN 929004 THEN 'manager' WHEN 929005 THEN 'orders' ELSE 'catalog' END,
   'invitationSeconds',600,'accessSeconds',3600));
  IF result->'invitation'->>'status'<>'pending' THEN RAISE EXCEPTION 'Staff issue fixture failed: %',result; END IF;
  result:=identity.staff_request(recipient,'claim',NULL,NULL,jsonb_build_object('tokenHash',code,
   'requestId',gen_random_uuid(),'expectedRevision',1,'accept',true));
  IF result->>'status'<>'accepted' THEN RAISE EXCEPTION 'Staff accept fixture failed: %',result; END IF;
 END LOOP;
END;
$staff$;


DO $test$
DECLARE owner_subject uuid:='00000000-0000-4000-8000-000000929002';
 customer uuid:='00000000-0000-4000-8000-000000929001';
 manager uuid:='00000000-0000-4000-8000-000000929004';
 orders_staff uuid:='00000000-0000-4000-8000-000000929005';
 catalog_staff uuid:='00000000-0000-4000-8000-000000929006';
 request1 uuid:='00000000-0000-4000-8000-000000929071';
 request2 uuid:='00000000-0000-4000-8000-000000929072';
 request3 uuid:='00000000-0000-4000-8000-000000929073';
 order_key uuid:='00000000-0000-4000-8000-000000929081';
 r jsonb; first jsonb; old_order bigint; new_order bigint;
BEGIN
 r:=merchants.owner_store_preparation_estimate(owner_subject,929002);
 IF r->>'revision' IS DISTINCT FROM '0' OR r->'minutes' IS DISTINCT FROM 'null'::jsonb
  OR merchants.owner_store_preparation_estimate(manager,929002) IS DISTINCT FROM r
  OR merchants.owner_store_preparation_estimate(orders_staff,929002) <> '404'::jsonb
  OR merchants.save_store_preparation_estimate(catalog_staff,929002,request1,0,15) <> '404'::jsonb
  OR merchants.save_store_preparation_estimate(manager,929002,request1,0,0) <> '400'::jsonb
 THEN RAISE EXCEPTION 'Estimate permissions or validation failed'; END IF;
 old_order:=commerce.create_order_with_tender(customer,929002,order_key,ARRAY[929002::bigint],ARRAY[1],
  'delivery',929002,'Address','Recipient','store',NULL,NULL,NULL,'wallet',false);
 IF old_order<=0 OR commerce.read_order_store_preparation_estimate(customer,old_order)->>'revision' IS DISTINCT FROM '0'
 THEN RAISE EXCEPTION 'Initial estimate snapshot failed'; END IF;
 first:=merchants.save_store_preparation_estimate(manager,929002,request1,0,15);
 IF first->>'revision' IS DISTINCT FROM '1' OR first->>'minutes' IS DISTINCT FROM '15'
  OR merchants.public_store_preparation_estimate(929002) IS DISTINCT FROM first
  OR merchants.save_store_preparation_estimate(owner_subject,929002,request2,0,20) <> '409'::jsonb
 THEN RAISE EXCEPTION 'Estimate save or CAS failed: %',first; END IF;
 new_order:=commerce.create_order_with_tender(customer,929002,gen_random_uuid(),ARRAY[929002::bigint],ARRAY[1],
  'delivery',929002,'Address','Recipient','store',NULL,NULL,NULL,'wallet',false);
 IF new_order<=0 OR commerce.read_order_store_preparation_estimate(customer,new_order)->>'minutes' IS DISTINCT FROM '15'
  OR commerce.read_order_store_preparation_estimate(owner_subject,new_order)->>'revision' IS DISTINCT FROM '1'
  OR commerce.read_order_store_preparation_estimate(orders_staff,new_order) <> '404'::jsonb
 THEN RAISE EXCEPTION 'Order snapshot or read permissions failed'; END IF;
 r:=merchants.save_store_preparation_estimate(owner_subject,929002,request2,1,NULL);
 IF r->>'revision' IS DISTINCT FROM '2' OR r->'minutes' IS DISTINCT FROM 'null'::jsonb
  OR merchants.save_store_preparation_estimate(manager,929002,request1,0,15) IS DISTINCT FROM first
  OR commerce.read_order_store_preparation_estimate(customer,new_order)->>'minutes' IS DISTINCT FROM '15'
  OR commerce.create_order_with_tender(customer,929002,order_key,ARRAY[929002::bigint],ARRAY[1],
    'delivery',929002,'Address','Recipient','store',NULL,NULL,NULL,'wallet',false)<>old_order
 THEN RAISE EXCEPTION 'Snapshot or historical request replay changed'; END IF;
 PERFORM identity.staff_request(owner_subject,'revoke',929002,'00000000-0000-4000-8000-000000929034',
  jsonb_build_object('requestId',gen_random_uuid(),'expectedRevision',2));
 IF merchants.save_store_preparation_estimate(manager,929002,request3,2,30) <> '404'::jsonb
 THEN RAISE EXCEPTION 'Revoked manager retained access'; END IF;
 BEGIN
  UPDATE commerce.order_store_preparation_estimates SET minutes=20 WHERE order_id=new_order;
  RAISE EXCEPTION 'Order snapshot was mutable';
 EXCEPTION WHEN check_violation THEN NULL; END;
 BEGIN
  DELETE FROM merchants.store_preparation_estimates WHERE store_id=929002;
  RAISE EXCEPTION 'Estimate history was mutable';
 EXCEPTION WHEN check_violation THEN NULL; END;
END $test$;
ROLLBACK;
