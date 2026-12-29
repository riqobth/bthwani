-- A published variable offer must be found through every discovery entry point.
BEGIN;
INSERT INTO identity.people(id) VALUES (907001);
INSERT INTO identity.identity_links(provider_subject,person_id)
 VALUES ('00000000-0000-4000-8000-000000902002',902002),
 ('00000000-0000-4000-8000-000000907001',907001);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (902002,902002);
INSERT INTO operators.operators(id,person_id,state) VALUES (907001,907001,'active');
DO $test$
DECLARE cat jsonb; product jsonb; offer jsonb; snapshot jsonb; alert jsonb; stock_key uuid; event bigint; item bigint; category_id bigint; owner uuid:='00000000-0000-4000-8000-000000902002';
 operator_subject uuid:='00000000-0000-4000-8000-000000907001';
BEGIN
 cat:=catalog.manage_product_category(operator_subject,'create',0,'00000000-0000-4000-8000-000000907002',NULL,
  '{"nameAr":"تصنيف قياس تجريبي","nameEn":"Measured probe","aliases":[],"active":true,"parentId":null,"sortOrder":10,"icon":"grid"}');
 IF jsonb_typeof(cat) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Category: %',cat; END IF;
 product:=catalog.create_categorized_public_product(operator_subject,'00000000-0000-4000-8000-000000907003',
  (cat->>'id')::bigint,'Synthetic measured product','','Unit','{}','04006381333948');
 IF jsonb_typeof(product) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Product: %',product; END IF;
 offer:=catalog.create_variable_sale_offer(owner,902002,(product->>'variantId')::bigint,
  '00000000-0000-4000-8000-000000907004','mass',200,'USD',10000,true);
 IF jsonb_typeof(offer) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Offer: %',offer; END IF;
 item:=(offer->>'itemId')::bigint;
 category_id:=(cat->>'id')::bigint;
 snapshot:=catalog.public_variable_offer(902002,item);
 IF snapshot IS NULL OR snapshot->>'rateMinor' IS DISTINCT FROM '200' OR
    snapshot->>'availableBase' IS DISTINCT FROM '10000' THEN
  RAISE EXCEPTION 'Direct measured offer missing or incorrect: %',snapshot;
 END IF;
 -- Store search uses the same published measured offer, with normalized category
 -- and title matching, intersected barcode and a stable ID cursor.
 IF catalog.public_variable_offers(902002,0,NULL,'Synthetic measured') IS DISTINCT FROM jsonb_build_array(snapshot)
  OR catalog.public_variable_offers(902002,0,NULL,'غ') IS DISTINCT FROM jsonb_build_array(snapshot)
  OR catalog.public_variable_offers(902002,0,NULL,'04006381333948') IS DISTINCT FROM jsonb_build_array(snapshot)
  OR catalog.public_variable_offers(902002,0,NULL,'4006381333948') IS DISTINCT FROM jsonb_build_array(snapshot)
  OR catalog.public_variable_offers(902002,0,NULL,'تصنيف قياس') IS DISTINCT FROM jsonb_build_array(snapshot)
  OR catalog.public_variable_offers(902002,0,NULL,'unmatched title') IS DISTINCT FROM '[]'::jsonb
  OR catalog.public_variable_offers(902002,item,NULL,'Synthetic') IS DISTINCT FROM '[]'::jsonb
  OR catalog.public_variable_offers(902002,0,'04006381333948','Synthetic') IS DISTINCT FROM jsonb_build_array(snapshot)
  OR catalog.public_variable_offers(902003,0,NULL,'Synthetic') IS DISTINCT FROM '[]'::jsonb THEN
  RAISE EXCEPTION 'Measured Store search did not preserve visibility, filtering or cursor';
 END IF;
 -- A product inquiry preserves the measured offer's title without a price.
 alert:=commerce.send_inquiry('00000000-0000-4000-8000-000000902001',902002,NULL,false,
  '00000000-0000-4000-8000-000000907005','Measured question',item);
 IF alert->>'itemId' IS DISTINCT FROM item::text OR alert->>'itemTitle' IS DISTINCT FROM snapshot->>'title'
  OR alert ? 'priceMinor' THEN RAISE EXCEPTION 'Measured inquiry context failed: %',alert; END IF;
 -- Smart collections use the same eligible measured projection and price basis.
 snapshot:=catalog.public_smart_collection(902002,'newest',24);
 IF NOT EXISTS(SELECT FROM jsonb_array_elements(snapshot->'items') e
  WHERE e->'entry'->>'kind'='measured' AND (e->'entry'->'offer'->>'itemId')::bigint=item
   AND e->'entry'->'offer'=catalog.public_variable_offer(902002,item) AND e->'discount'='null'::jsonb)
 THEN RAISE EXCEPTION 'Measured offer missing from newest collection: %',snapshot; END IF;
 INSERT INTO promotions.coupons(store_id,code,title,discount_type,discount_value,min_subtotal_minor,active)
 VALUES (902002,'MEASURE10','خصم قياس','percent_bps',1000,0,true);
 INSERT INTO promotions.campaigns(store_id,coupon_id,title,starts_at,ends_at,enabled)
 SELECT 902002,id,'حملة قياس',statement_timestamp()-interval '1 hour',statement_timestamp()+interval '1 day',true
 FROM promotions.coupons WHERE store_id=902002 AND code='MEASURE10';
 snapshot:=catalog.public_smart_collection(902002,'discounted',24);
 IF NOT EXISTS(SELECT FROM jsonb_array_elements(snapshot->'items') e
  WHERE e->'entry'->>'kind'='measured' AND (e->'entry'->'offer'->>'itemId')::bigint=item
   AND e->'discount'->>'estimatedDiscountMinor'='20' AND e->'discount'->>'estimatedPriceMinor'='180')
 THEN RAISE EXCEPTION 'Measured discount basis incorrect: %',snapshot; END IF;
 snapshot:=catalog.public_variable_offer(902002,item);
 SET CONSTRAINTS notifications.flush_offer_alert_signals IMMEDIATE;
 SELECT stock_id INTO stock_key FROM catalog.store_items WHERE id=item;
 -- A measured quantity must have an exact minor-unit price and wallet terms.
 PERFORM set_config('session_replication_role','replica',true);
 INSERT INTO finance.store_agreement_versions
  (id,store_id,currency,commission_bps,commission_basis,collector,payment_mode,rounding,effective,scope)
  VALUES ('00000000-0000-4000-8000-000000931002',902002,'USD',500,'order_total','platform','cash','truncate_minor',
   tstzrange(now()-interval '1 hour',now()+interval '1 hour','[)'),'synthetic_preview');
 INSERT INTO finance.agreement_activations(version_id,store_id,currency,effective,activated_by,evidence_ref)
  VALUES ('00000000-0000-4000-8000-000000931002',902002,'USD',
   tstzrange(now()-interval '1 hour',now()+interval '1 hour','[)'),902002,gen_random_uuid());
 IF catalog.offer_orderable(item) THEN RAISE EXCEPTION 'Measured cash checkout was accepted'; END IF;
 DELETE FROM finance.agreement_activations WHERE store_id=902002 AND currency='USD';
 DELETE FROM finance.store_agreement_versions WHERE id='00000000-0000-4000-8000-000000931002';
 UPDATE catalog.store_items SET price_minor=1 WHERE id=item;
 UPDATE inventory.stock SET available_qty=1 WHERE id=stock_key;
 PERFORM set_config('session_replication_role','origin',true);
 IF catalog.offer_in_stock(item) OR catalog.offer_orderable(item) THEN
  RAISE EXCEPTION 'An unpriceable measured quantity was accepted';
 END IF;
 alert:=notifications.offer_alert('00000000-0000-4000-8000-000000902001',item,true,false);
 UPDATE inventory.stock SET available_qty=1000 WHERE id=stock_key;
 FOR event IN SELECT notifications.next_offer_alert_events() LOOP
  PERFORM notifications.process_offer_alert_event(event);
 END LOOP;
 alert:=notifications.offer_alert('00000000-0000-4000-8000-000000902001',item,NULL,false);
 IF alert->>'notified' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Priceable measured restock was missed'; END IF;
 PERFORM notifications.offer_alert('00000000-0000-4000-8000-000000902001',item,false,false);
 PERFORM set_config('session_replication_role','replica',true);
 UPDATE catalog.store_items SET price_minor=200 WHERE id=item;
 UPDATE inventory.stock SET available_qty=10000 WHERE id=stock_key;
 PERFORM set_config('session_replication_role','origin',true);
 alert:=notifications.offer_alert('00000000-0000-4000-8000-000000902001',item,true,false);
 IF alert->>'measured' IS DISTINCT FROM 'true' OR alert->>'notified' IS DISTINCT FROM 'false' THEN
  RAISE EXCEPTION 'Measured subscription failed: %',alert;
 END IF;
 UPDATE inventory.stock SET available_qty=0 WHERE id=stock_key;
 PERFORM notifications.reconcile_offer_alert(item);
 FOR event IN SELECT notifications.next_offer_alert_events() LOOP
  PERFORM notifications.process_offer_alert_event(event);
 END LOOP;
 UPDATE merchants.store_availability SET pickup_enabled=false,delivery_enabled=true WHERE store_id=902002;
 UPDATE inventory.stock SET available_qty=10000 WHERE id=stock_key;
 PERFORM notifications.reconcile_offer_alert(item);
 FOR event IN SELECT notifications.next_offer_alert_events() LOOP
  PERFORM notifications.process_offer_alert_event(event);
 END LOOP;
 alert:=notifications.offer_alert('00000000-0000-4000-8000-000000902001',item,NULL,false);
 IF alert->>'notified' IS DISTINCT FROM 'false' THEN RAISE EXCEPTION 'Measured offer notified without pickup'; END IF;
 UPDATE merchants.store_availability SET pickup_enabled=true,delivery_enabled=false WHERE store_id=902002;
 PERFORM notifications.reconcile_offer_alert(item);
 FOR event IN SELECT notifications.next_offer_alert_events() LOOP
  PERFORM notifications.process_offer_alert_event(event);
 END LOOP;
 alert:=notifications.offer_alert('00000000-0000-4000-8000-000000902001',item,NULL,false);
 IF alert->>'notified' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Measured restock was not notified: %',alert; END IF;
 PERFORM notifications.offer_alert('00000000-0000-4000-8000-000000902001',item,false,false);
 IF merchants.set_marketplace_consent(owner,902002,1,true)<>2 THEN
  RAISE EXCEPTION 'Could not enable discovery';
 END IF;
 IF NOT EXISTS(SELECT FROM jsonb_array_elements(catalog.discovery_search_offers('Synthetic',0)) x WHERE x=snapshot) OR
    NOT EXISTS(SELECT FROM jsonb_array_elements(catalog.discovery_search_offers('Synthetic',0)) x WHERE x->>'id'='902002') OR
    catalog.discovery_category_offers(category_id,0) IS DISTINCT FROM jsonb_build_array(snapshot) OR
    catalog.discovery_variable_barcode_offers('04006381333948',0) IS DISTINCT FROM jsonb_build_array(snapshot) THEN
  RAISE EXCEPTION 'Discovery does not return the same measured offer alongside discrete offers';
 END IF;
 IF catalog.discovery_category_offers(category_id,1) IS DISTINCT FROM '[]'::jsonb THEN
  RAISE EXCEPTION 'Category paging repeated a measured offer';
 END IF;
 IF merchants.set_marketplace_consent(owner,902002,2,false)<>3 THEN
  RAISE EXCEPTION 'Could not withdraw discovery';
 END IF;
 IF catalog.public_variable_offer(902002,item) IS DISTINCT FROM snapshot OR
    catalog.discovery_search_offers('Synthetic measured product',0) IS DISTINCT FROM '[]'::jsonb OR
    catalog.discovery_category_offers(category_id,0) IS DISTINCT FROM '[]'::jsonb OR
    catalog.discovery_variable_barcode_offers('04006381333948',0) IS DISTINCT FROM '[]'::jsonb THEN
  RAISE EXCEPTION 'Withdrawal did not affect only discovery';
 END IF;
 -- Measured price alerts compare the rate per 1000 base units.
 alert:=notifications.offer_price_alert('00000000-0000-4000-8000-000000902001',item,true,false);
 IF alert->>'measured' IS DISTINCT FROM 'true' OR alert->>'referencePriceMinor' IS DISTINCT FROM '200'
  OR alert->>'referenceUnit' IS DISTINCT FROM 'غ' THEN RAISE EXCEPTION 'Measured price baseline failed: %',alert; END IF;
 UPDATE catalog.store_items SET price_minor=100 WHERE id=item;
 FOR event IN SELECT notifications.next_offer_alert_events() LOOP
  PERFORM notifications.process_offer_alert_event(event);
 END LOOP;
 alert:=notifications.offer_price_alert('00000000-0000-4000-8000-000000902001',item,NULL,false);
 IF alert->>'notifiedPriceMinor' IS DISTINCT FROM '100' OR alert->>'notified' IS DISTINCT FROM 'true'
  THEN RAISE EXCEPTION 'Measured price drop was not notified: %',alert; END IF;
END $test$;
ROLLBACK;
