-- A second synthetic Store has independent offers, stock and pickup identity.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.identity_links(provider_subject,person_id)
 VALUES ('00000000-0000-4000-8000-000000902002',902002);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (902002,902002),(902002,902004);
INSERT INTO merchants.stores(id,name) VALUES (902004,'Synthetic second Store');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES (902004,902002);
INSERT INTO merchants.store_drafts(store_id,request_id,original_name,city,address,stage,published_at)
 VALUES (902004,'00000000-0000-4000-8000-000000902040','Synthetic second Store','City','Second address','published',now());
INSERT INTO merchants.store_availability(store_id,pickup_enabled,delivery_enabled) VALUES (902004,true,false);
INSERT INTO merchants.store_branches(store_id,id,name,address,service_area_id,enabled,pickup_public)
 VALUES (902004,'00000000-0000-4000-8000-000000902041','Second branch','Second address',902002,true,true);
INSERT INTO catalog.products(id,title,scope_store_id) OVERRIDING SYSTEM VALUE VALUES (902004,'Second item',902004);
INSERT INTO catalog.variants(id,product_id,label,gtin) OVERRIDING SYSTEM VALUE VALUES (902005,902004,'Unit',NULL);
INSERT INTO catalog.store_skus(id,variant_id,store_id) VALUES ('00000000-0000-4000-8000-000000902042',902005,902004);
INSERT INTO inventory.stock(id,sku_id,unit,available_qty)
 VALUES ('00000000-0000-4000-8000-000000902043','00000000-0000-4000-8000-000000902042','unit',2);
INSERT INTO catalog.store_items(id,store_id,request_id,unit,price_minor,currency,sku_id,stock_id)
 VALUES (902004,902004,'00000000-0000-4000-8000-000000902044','unit',275,'USD',
 '00000000-0000-4000-8000-000000902042','00000000-0000-4000-8000-000000902043');
SET LOCAL session_replication_role=origin;
DO $$
DECLARE
 customer uuid:='00000000-0000-4000-8000-000000902001';
 owner_subject uuid:='00000000-0000-4000-8000-000000902002';
 request_key uuid:='00000000-0000-4000-8000-000000902050';
 first_order bigint; second_order bigint; account_id bigint; held bigint;
 owner_order bigint; owner_account bigint;
BEGIN
 first_order:=commerce.create_order_with_tender(customer,902002,request_key,ARRAY[902002::bigint],
  ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false);
 IF first_order<=0 THEN RAISE EXCEPTION 'First checkout failed: %',first_order; END IF;
 account_id:=finance.ensure_account('customer',902001,'available','USD');
 UPDATE finance.accounts SET balance_minor=balance_minor+1000 WHERE id=account_id;
 held:=finance.hold_order_payment_fenced(customer,first_order,'00000000-0000-4000-8000-000000902051',1,100,'USD');
 IF held<=0 OR commerce.transition_store_order(owner_subject,902002,first_order,1,'accept')<>2 THEN
  RAISE EXCEPTION 'Could not confirm original order'; END IF;
 IF commerce.create_order_with_tender(customer,902004,request_key,ARRAY[902004::bigint],
  ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false)<>-1 THEN
  RAISE EXCEPTION 'A confirmed order was replayed at another Store'; END IF;
 IF commerce.create_order_with_tender(customer,902002,'00000000-0000-4000-8000-000000902052',
  ARRAY[902004::bigint],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false)<>-3 THEN
  RAISE EXCEPTION 'Another Store offer was accepted'; END IF;
 IF commerce.create_order_with_pickup(customer,902002,'00000000-0000-4000-8000-000000902053',
  ARRAY[902002::bigint],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,'00000000-0000-4000-8000-000000902041',1)<>-1 THEN
  RAISE EXCEPTION 'Another Store branch was accepted'; END IF;
 BEGIN
  UPDATE commerce.orders SET store_id=902004 WHERE id=first_order;
  RAISE EXCEPTION 'Store identity was mutable';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
 IF commerce.create_order_with_tender(customer,902004,'00000000-0000-4000-8000-000000902054',
  ARRAY[902004::bigint],ARRAY[3],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false)<>-3 THEN
  RAISE EXCEPTION 'Second Store exceeded its own stock'; END IF;
 second_order:=commerce.create_order_with_tender(customer,902004,'00000000-0000-4000-8000-000000902055',
  ARRAY[902004::bigint],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false);
 IF second_order<=0 OR second_order=first_order OR
  NOT EXISTS(SELECT FROM commerce.orders WHERE id=first_order AND store_id=902002 AND status='accepted' AND total_minor=100) OR
  NOT EXISTS(SELECT FROM commerce.orders WHERE id=second_order AND store_id=902004 AND total_minor=275) OR
  NOT EXISTS(SELECT FROM commerce.order_items WHERE order_id=second_order AND item_id=902004 AND
    stock_id='00000000-0000-4000-8000-000000902043' AND unit_price_minor=275) THEN
  RAISE EXCEPTION 'Independent Store order snapshots were not preserved'; END IF;
 -- A Store owner can also purchase as an ordinary Customer.
 owner_account:=finance.ensure_account('customer',902002,'available','USD');
 UPDATE finance.accounts SET balance_minor=balance_minor+500 WHERE id=owner_account;
 owner_order:=commerce.create_order_with_tender(owner_subject,902002,
  '00000000-0000-4000-8000-000000902056',ARRAY[902002::bigint],ARRAY[1],
  'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false);
 IF owner_order IS NULL OR owner_order<=0 THEN RAISE EXCEPTION 'Owner checkout failed: %',owner_order; END IF;
 held:=finance.hold_order_payment_fenced(owner_subject,owner_order,
  '00000000-0000-4000-8000-000000902057',1,100,'USD');
 IF held IS NULL OR held<=0 THEN RAISE EXCEPTION 'Owner payment failed: %',held; END IF;
 IF commerce.transition_store_order(owner_subject,902002,owner_order,1,'accept') IS DISTINCT FROM 2 THEN
  RAISE EXCEPTION 'Owner Store acceptance failed'; END IF;
 IF commerce.create_order_with_tender(owner_subject,902002,'00000000-0000-4000-8000-000000902056',
  ARRAY[902002::bigint],ARRAY[1],'pickup',NULL,NULL,NULL,NULL,NULL,NULL,NULL,'wallet',false) IS DISTINCT FROM owner_order THEN
  RAISE EXCEPTION 'Owner checkout replay failed'; END IF;
 IF finance.hold_order_payment_fenced(owner_subject,owner_order,'00000000-0000-4000-8000-000000902057',1,100,'USD') IS DISTINCT FROM held THEN
  RAISE EXCEPTION 'Owner payment replay failed'; END IF;
 IF (SELECT balance_minor FROM finance.accounts WHERE id=owner_account) IS DISTINCT FROM 400 OR
  NOT EXISTS(SELECT FROM commerce.orders WHERE id=owner_order AND customer_person_id=902002
   AND store_id=902002 AND status='accepted' AND total_minor=100) THEN
  RAISE EXCEPTION 'Owner order or balance incorrect'; END IF;
END $$;
ROLLBACK;
