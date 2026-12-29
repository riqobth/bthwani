-- Verify scoped read models against accepted changes without mutating checkout facts.
BEGIN;
SET LOCAL session_replication_role=replica;
INSERT INTO identity.people(id) VALUES(912001),(912002),(912003);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000912001',912001),
 ('00000000-0000-4000-8000-000000912002',912002),
 ('00000000-0000-4000-8000-000000912003',912003);
INSERT INTO merchants.stores(id,name) VALUES(912010,'Synthetic');
INSERT INTO merchants.merchants(id,person_id,state) VALUES(912002,912002,'active');
INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES(912010,912002);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES(912002,912010);
INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor)
 VALUES(912100,'00000000-0000-4000-8000-000000912100',912001,912010,'accepted','XTS',800);
INSERT INTO commerce.order_items(order_id,item_id,title,unit,unit_price_minor,quantity,line_total_minor,stock_id,catalog_stock_id)
 VALUES(912100,912101,'First','unit',300,1,300,'00000000-0000-4000-8000-000000912021','00000000-0000-4000-8000-000000912021'),
       (912100,912102,'Second','unit',700,1,700,'00000000-0000-4000-8000-000000912022','00000000-0000-4000-8000-000000912022');
INSERT INTO promotions.order_redemptions(order_id,coupon_id,store_id,code,title,funding_source,discount_type,
 discount_value,currency,subtotal_minor,discount_minor,final_total_minor)
 VALUES(912100,912001,912010,'TEST','Synthetic','merchant','fixed_minor',200,'XTS',1000,200,800);
INSERT INTO commerce.order_item_removal_proposals(id,order_id,expected_revision,merchant_person_id,item_ids,reason,quote)
 VALUES('00000000-0000-4000-8000-000000912041',912100,1,912002,ARRAY[912101::bigint],'Synthetic',
 '{"newTotalMinor":500,"subtotalMinor":700,"discountMinor":200}');
SET LOCAL session_replication_role=origin;
DO $$
DECLARE p uuid:='00000000-0000-4000-8000-000000912041'; j jsonb;
BEGIN
 IF NOT EXISTS(SELECT FROM commerce.customer_orders WHERE id=912100 AND
  provider_subject='00000000-0000-4000-8000-000000912001' AND item_removal_pending AND total_minor=800)
  OR NOT EXISTS(SELECT FROM commerce.store_orders WHERE id=912100 AND item_removal_pending)
  OR EXISTS(SELECT FROM commerce.store_orders WHERE id=912100 AND provider_subject='00000000-0000-4000-8000-000000912003')
 THEN RAISE EXCEPTION 'Pending proposal scope or original totals incorrect'; END IF;
 INSERT INTO commerce.order_item_removal_decisions(proposal_id,request_id,payer_person_id,accepted,result_revision)
 VALUES(p,'00000000-0000-4000-8000-000000912042',912001,true,2);
 UPDATE commerce.orders SET revision=2 WHERE id=912100;
 IF NOT EXISTS(SELECT FROM commerce.customer_orders WHERE id=912100 AND NOT item_removal_pending AND total_minor=500)
  OR NOT EXISTS(SELECT FROM commerce.store_orders WHERE id=912100 AND NOT item_removal_pending AND total_minor=500)
  OR NOT EXISTS(SELECT FROM commerce.operator_order_monitor WHERE id=912100 AND total_minor=500)
  OR (SELECT array_agg(item_id ORDER BY item_id) FROM commerce.customer_order_items WHERE order_id=912100)<>ARRAY[912102::bigint]
  OR (SELECT array_agg(item_id ORDER BY item_id) FROM commerce.store_order_items WHERE order_id=912100)<>ARRAY[912102::bigint]
  OR (SELECT array_agg(item_id ORDER BY item_id) FROM commerce.operator_order_items WHERE order_id=912100)<>ARRAY[912102::bigint]
  OR (SELECT count(*) FROM commerce.order_items WHERE order_id=912100)<>2
  OR (SELECT total_minor FROM commerce.orders WHERE id=912100)<>800
 THEN RAISE EXCEPTION 'Effective projection did not preserve original facts'; END IF;
 j:=promotions.order_redemption_for_customer('00000000-0000-4000-8000-000000912001',912100);
 IF (j->>'subtotalMinor')::bigint<>700 OR (j->>'discountMinor')::bigint<>200 OR (j->>'finalTotalMinor')::bigint<>500
  OR promotions.order_redemption_for_store('00000000-0000-4000-8000-000000912002',912010,912100) IS DISTINCT FROM j
 THEN RAISE EXCEPTION 'Effective coupon readback incorrect'; END IF;
END $$;
ROLLBACK;
