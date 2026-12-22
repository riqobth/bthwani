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
-- Setup uses historical commerce fixtures under the database owner.
-- Runtime table privileges are checked separately by the migration verifier.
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


    bthwani_order := commerce.create_order_with_delivery_source(cust,target_store,'89930000-0000-4000-8000-000000000010',ARRAY[item_id]::bigint[],ARRAY[1],'delivery',area_id,'شارع بثواني','أحمد','bthwani');
    ASSERT bthwani_order>0;
    ASSERT finance.hold_order_payment(cust,bthwani_order,'89930000-0000-4000-8000-000000000011')>0;
    ASSERT commerce.transition_store_order(merch,target_store,bthwani_order,1,'accept')=2;
    ASSERT commerce.transition_store_order(merch,target_store,bthwani_order,2,'mark_ready')=3;
    ASSERT fulfillment.act(cust,bthwani_order,3,'request',NULL)=4;
    ASSERT fulfillment.start_live_location(platform_cap,bthwani_order,'89950000-0000-4000-8000-000000000040')=404;
    ASSERT fulfillment.act(platform_cap,bthwani_order,4,'claim',NULL)=5;
    ASSERT fulfillment.start_live_location(platform_cap,bthwani_order,'89950000-0000-4000-8000-000000000040')=404;
    ASSERT commerce.transition_store_order(merch,target_store,bthwani_order,5,'authorize')=6;
    ASSERT fulfillment.write_live_location(platform_cap,bthwani_order,'89950000-0000-4000-8000-000000000040',15,44)=404;
    ASSERT fulfillment.start_live_location(store_cap,bthwani_order,'89940000-0000-4000-8000-000000000040')=404;
    -- A displaced session cannot replace its successor.
    ASSERT fulfillment.start_live_location(platform_cap,bthwani_order,'89950000-0000-4000-8000-000000000044')=200;
    ASSERT fulfillment.start_live_location(platform_cap,bthwani_order,'89950000-0000-4000-8000-000000000045')=200;
    ASSERT fulfillment.start_live_location(platform_cap,bthwani_order,'89950000-0000-4000-8000-000000000044')=409,
      'displaced session restarted';
    ASSERT fulfillment.write_live_location(platform_cap,bthwani_order,'89950000-0000-4000-8000-000000000045',15,44)=200;
    -- A stop can arrive before a delayed start.
    ASSERT fulfillment.clear_live_location_session(platform_cap,bthwani_order,'89950000-0000-4000-8000-000000000043')=200;
    ASSERT fulfillment.start_live_location(platform_cap,bthwani_order,'89950000-0000-4000-8000-000000000043')=409;
    ASSERT fulfillment.start_live_location(platform_cap,bthwani_order,'89950000-0000-4000-8000-000000000040')=200;
    ASSERT fulfillment.start_live_location(platform_cap,bthwani_order,'89950000-0000-4000-8000-000000000040')=200;
    ASSERT fulfillment.write_live_location(platform_cap,bthwani_order,'89950000-0000-4000-8000-000000000040',91,44)=400;
    ASSERT fulfillment.write_live_location(store_cap,bthwani_order,'89950000-0000-4000-8000-000000000040',15,44)=404;
    ASSERT fulfillment.write_live_location(platform_cap,bthwani_order,'89950000-0000-4000-8000-000000000041',15,44)=404;
    ASSERT fulfillment.write_live_location(platform_cap,bthwani_order,'89950000-0000-4000-8000-000000000040',15,44)=200;
    ASSERT EXISTS(SELECT FROM fulfillment.read_live_location(cust,bthwani_order) WHERE latitude=15 AND longitude=44);
    ASSERT NOT EXISTS(SELECT FROM fulfillment.read_live_location(merch,bthwani_order));
    ASSERT NOT EXISTS(SELECT FROM fulfillment.read_live_location(store_cap,bthwani_order));
    ASSERT fulfillment.clear_live_location(store_cap,bthwani_order)=200;
    ASSERT EXISTS(SELECT FROM fulfillment.read_live_location(cust,bthwani_order));
    ASSERT fulfillment.clear_live_location(platform_cap,bthwani_order)=200;
    ASSERT fulfillment.start_live_location(platform_cap,bthwani_order,'89950000-0000-4000-8000-000000000040')=409;
    ASSERT NOT EXISTS(SELECT FROM fulfillment.read_live_location(cust,bthwani_order));
    ASSERT fulfillment.write_live_location(platform_cap,bthwani_order,'89950000-0000-4000-8000-000000000040',15,44)=404;
    ASSERT fulfillment.start_live_location(platform_cap,bthwani_order,'89950000-0000-4000-8000-000000000042')=200;
    -- A stale stop fences only its own session and cannot erase the replacement.
    ASSERT fulfillment.clear_live_location_session(platform_cap,bthwani_order,'89950000-0000-4000-8000-000000000040')=200;
    ASSERT fulfillment.start_live_location(platform_cap,bthwani_order,'89950000-0000-4000-8000-000000000040')=409;
    ASSERT fulfillment.write_live_location(platform_cap,bthwani_order,'89950000-0000-4000-8000-000000000042',15,44)=200;

    ASSERT fulfillment.act(platform_cap,bthwani_order,6,'pickup',NULL)=7;
    SELECT handoff_code INTO STRICT proof FROM fulfillment.captain_board WHERE order_id=bthwani_order AND provider_subject=platform_cap;
    ASSERT fulfillment.act(cust,bthwani_order,7,'receive',proof)=8;
    ASSERT NOT EXISTS(SELECT FROM fulfillment.read_live_location(cust,bthwani_order));
    ASSERT fulfillment.write_live_location(platform_cap,bthwani_order,'89950000-0000-4000-8000-000000000042',15,44)=404;
END;
$$;
ROLLBACK;
