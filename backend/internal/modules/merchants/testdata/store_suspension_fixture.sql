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

UPDATE merchants.store_drafts SET marketplace_consent=true WHERE store_id=929002;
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


COMMIT;
