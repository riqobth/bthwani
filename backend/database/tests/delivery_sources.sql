\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
INSERT INTO identity.people(id) VALUES (8991),(8992),(8993),(8994),(8995);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89910000-0000-4000-8000-000000000001',8991),
 ('89920000-0000-4000-8000-000000000001',8992),
 ('89930000-0000-4000-8000-000000000001',8993),
 ('89940000-0000-4000-8000-000000000001',8994),
 ('89950000-0000-4000-8000-000000000001',8995);
INSERT INTO operators.operators(id,person_id,state) VALUES (8991,8991,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (8992,8992,'active');
INSERT INTO fulfillment.captains(person_id,active,available_until) VALUES
 (8994,true,now() + interval '1 hour'),
 (8995,true,now() + interval '1 hour');
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
    op uuid := '89910000-0000-4000-8000-000000000001';
    merch uuid := '89920000-0000-4000-8000-000000000001';
    cust uuid := '89930000-0000-4000-8000-000000000001';
    store_cap uuid := '89940000-0000-4000-8000-000000000001';
    platform_cap uuid := '89950000-0000-4000-8000-000000000001';
    city_id bigint;
    area_id bigint;
    target_store bigint;
    item_id bigint;
    bthwani_order bigint;
    store_order bigint;
    proof text;
    reviewed jsonb;
    legacy jsonb;
BEGIN
    city_id := geography.create_city(op,'YE','مدينة المصدر');
    area_id := geography.create_service_area(op,city_id,'منطقة الاختبار');
    target_store := merchants.create_draft(merch,'89920000-0000-4000-8000-000000000002','متجر المصدر');
    ASSERT merchants.save_draft(merch,target_store,1,'متجر المصدر','مدينة المصدر','شارع الاختبار','بقالة','submitted') = 2;
    ASSERT merchants.review_submission(op,target_store,2,'publish','') = 3;
    ASSERT merchants.set_store_availability(merch,target_store,1,true,'',true,true,next_service_area_ids => ARRAY[area_id]::bigint[]) = 2;
    ASSERT fulfillment.set_store_captain(merch,target_store,8994,true) = 8994;
    item_id := catalog.create_item(merch,target_store,'89920000-0000-4000-8000-000000000003','طلب توصيل','قطعة',500,'YER',10,true);
    ASSERT item_id > 0;
    ASSERT finance.credit_customer_wallet(op,8993,'89910000-0000-4000-8000-000000000010',2000,'YER') > 0;

    legacy := jsonb_build_object('requestId','89930000-0000-4000-8000-000000000014','storeId',target_store,
        'items',jsonb_build_array(jsonb_build_object('itemId',item_id,'quantity',1)));
    reviewed := legacy || jsonb_build_object('handoverMethod','delivery','deliverySource','bthwani',
        'deliveryDestination',jsonb_build_object('serviceAreaId',area_id,'address','شارع بثواني','recipientName','أحمد'));
    ASSERT commerce.save_checkout_attempt(cust,'89930000-0000-4000-8000-000000000014',reviewed) = 1;
    ASSERT commerce.active_checkout_attempt(cust) = legacy;
    ASSERT commerce.active_checkout_attempt(cust,false) = legacy;
    ASSERT commerce.active_checkout_attempt(cust,true) = reviewed;
    ASSERT commerce.active_checkout_attempt(merch,true) = 'null'::jsonb;
    ASSERT commerce.close_checkout_attempt(cust,'89930000-0000-4000-8000-000000000014') = 1;

    bthwani_order := commerce.create_order_with_delivery_source(cust,target_store,'89930000-0000-4000-8000-000000000010',ARRAY[item_id]::bigint[],ARRAY[1],'delivery',area_id,'شارع بثواني','أحمد','bthwani');
    ASSERT bthwani_order > 0;
    ASSERT commerce.create_order_with_delivery_source(cust,target_store,'89930000-0000-4000-8000-000000000010',ARRAY[item_id]::bigint[],ARRAY[1],'delivery',area_id,'شارع بثواني','أحمد','bthwani') = bthwani_order;
    ASSERT commerce.create_order_with_delivery_source(cust,target_store,'89930000-0000-4000-8000-000000000010',ARRAY[item_id]::bigint[],ARRAY[1],'delivery',area_id,'شارع بثواني','أحمد','store') = -1;
    ASSERT (SELECT delivery_source FROM commerce.customer_orders WHERE id=bthwani_order) = 'bthwani';
    ASSERT finance.hold_order_payment(cust,bthwani_order,'89930000-0000-4000-8000-000000000011') > 0;
    ASSERT commerce.transition_store_order(merch,target_store,bthwani_order,1,'accept') = 2;
    ASSERT commerce.transition_store_order(merch,target_store,bthwani_order,2,'mark_ready') = 3;
    ASSERT fulfillment.act(cust,bthwani_order,3,'request',NULL) = 4;
    ASSERT (SELECT count(*) FROM fulfillment.captain_board WHERE order_id=bthwani_order) = 2;
    IF EXISTS (SELECT FROM information_schema.columns WHERE table_schema='fulfillment'
        AND table_name='captain_board' AND column_name='pickup_store_name') THEN
        ASSERT NOT EXISTS (SELECT FROM fulfillment.captain_board WHERE order_id=bthwani_order
            AND (pickup_store_name IS NOT NULL OR pickup_city IS NOT NULL OR pickup_address IS NOT NULL));
    END IF;
    ASSERT operators.set_merchant_state(op,8992,'suspended') = 8992;
    ASSERT NOT EXISTS (SELECT FROM fulfillment.captain_board WHERE order_id=bthwani_order);
    ASSERT fulfillment.act(platform_cap,bthwani_order,4,'claim',NULL) = 0;
    ASSERT operators.set_merchant_state(op,8992,'active') = 8992;
    ASSERT (SELECT count(*) FROM fulfillment.captain_board WHERE order_id=bthwani_order) = 2;
    ASSERT NOT EXISTS (SELECT FROM fulfillment.captain_board WHERE order_id=bthwani_order
        AND (delivery_source IS DISTINCT FROM 'bthwani' OR delivery_address IS NOT NULL OR recipient_name IS NOT NULL OR handoff_code <> ''));
    ASSERT fulfillment.act(platform_cap,bthwani_order,4,'claim',NULL) = 5;
    IF EXISTS (SELECT FROM information_schema.columns WHERE table_schema='fulfillment'
        AND table_name='captain_board' AND column_name='pickup_store_name') THEN
        ASSERT EXISTS (SELECT FROM fulfillment.captain_board WHERE order_id=bthwani_order
            AND provider_subject=platform_cap AND pickup_store_name='متجر المصدر'
            AND pickup_city='مدينة المصدر' AND pickup_address='شارع الاختبار');
    END IF;
    ASSERT fulfillment.act(store_cap,bthwani_order,4,'claim',NULL) = 0;
    ASSERT fulfillment.set_availability(platform_cap,1,0) = 2;
    ASSERT commerce.transition_store_order(merch,target_store,bthwani_order,5,'authorize') = 6;
    ASSERT fulfillment.act(platform_cap,bthwani_order,6,'pickup',NULL) = 7;
    SELECT handoff_code INTO STRICT proof FROM fulfillment.captain_board
        WHERE order_id=bthwani_order AND provider_subject=platform_cap AND delivery_source='bthwani' AND delivery_address='شارع بثواني';
    ASSERT length(proof) = 8;
    ASSERT fulfillment.act(cust,bthwani_order,7,'receive',proof) = 8;
    ASSERT fulfillment.act(cust,bthwani_order,7,'receive',proof) = 8;
    ASSERT NOT EXISTS (SELECT FROM fulfillment.captain_board WHERE order_id=bthwani_order);
    ASSERT fulfillment.set_availability(platform_cap,2,60) = 3;

    store_order := commerce.create_order_with_delivery_source(cust,target_store,'89930000-0000-4000-8000-000000000012',ARRAY[item_id]::bigint[],ARRAY[1],'delivery',area_id,'شارع المتجر','أحمد','store');
    ASSERT store_order > 0;
    ASSERT finance.hold_order_payment(cust,store_order,'89930000-0000-4000-8000-000000000013') > 0;
    ASSERT commerce.transition_store_order(merch,target_store,store_order,1,'accept') = 2;
    ASSERT commerce.transition_store_order(merch,target_store,store_order,2,'mark_ready') = 3;
    ASSERT fulfillment.act(cust,store_order,3,'request',NULL) = 4;
    ASSERT (SELECT count(*) FROM fulfillment.captain_board WHERE order_id=store_order) = 1;
    ASSERT EXISTS (SELECT FROM fulfillment.captain_board WHERE order_id=store_order AND provider_subject=store_cap AND delivery_source='store');
    ASSERT NOT EXISTS (SELECT FROM fulfillment.captain_board WHERE order_id=store_order AND provider_subject=platform_cap);
    ASSERT (SELECT delivery_source FROM commerce.store_orders WHERE id=store_order) = 'store';

    ASSERT fulfillment.act(platform_cap,store_order,4,'claim',NULL) = 0;
    ASSERT fulfillment.act(store_cap,store_order,4,'claim',NULL) = 5;
    ASSERT fulfillment.set_store_captain(merch,target_store,8994,false) = 8994;
    ASSERT NOT EXISTS (SELECT FROM fulfillment.captain_board WHERE order_id=store_order);
    ASSERT commerce.transition_store_order(merch,target_store,store_order,5,'authorize') = -1;
    ASSERT fulfillment.set_store_captain(merch,target_store,8994,true) = 8994;
    ASSERT commerce.transition_store_order(merch,target_store,store_order,5,'authorize') = 6;
    ASSERT fulfillment.set_store_captain(merch,target_store,8994,false) = 8994;
    ASSERT NOT EXISTS (SELECT FROM fulfillment.captain_board WHERE order_id=store_order);
    ASSERT fulfillment.act(store_cap,store_order,6,'pickup',NULL) = 0;
    ASSERT commerce.transition_store_order(merch,target_store,store_order,6,'reoffer') = 7;
    ASSERT NOT EXISTS (SELECT FROM fulfillment.captain_board WHERE order_id=store_order);
    ASSERT fulfillment.set_store_captain(merch,target_store,8994,true) = 8994;
    ASSERT fulfillment.act(store_cap,store_order,7,'claim',NULL) = 8;
    ASSERT commerce.transition_store_order(merch,target_store,store_order,8,'authorize') = 9;
    ASSERT fulfillment.act(store_cap,store_order,9,'pickup',NULL) = 10;
    ASSERT fulfillment.set_store_captain(merch,target_store,8994,false) = 8994;
    ASSERT commerce.transition_store_order(merch,target_store,store_order,10,'reoffer') = -1;
    SELECT handoff_code INTO STRICT proof FROM fulfillment.captain_board
        WHERE order_id=store_order AND provider_subject=store_cap AND delivery_source='store' AND stage='picked_up';
    ASSERT length(proof) = 8;
    ASSERT fulfillment.act(cust,store_order,10,'receive',proof) = 11;
    ASSERT NOT EXISTS (SELECT FROM fulfillment.captain_board WHERE order_id=store_order);
END;
$$;
ROLLBACK;
