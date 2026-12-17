\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
INSERT INTO identity.people(id) VALUES (8911),(8912),(8913),(8914),(8915);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89110000-0000-4000-8000-000000000001',8911),
 ('89120000-0000-4000-8000-000000000001',8912),
 ('89130000-0000-4000-8000-000000000001',8913),
 ('89140000-0000-4000-8000-000000000001',8914),
 ('89150000-0000-4000-8000-000000000001',8915);
INSERT INTO operators.operators(id,person_id,state) VALUES (8911,8911,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (8912,8912,'active');
INSERT INTO fulfillment.captains(person_id,active,available_until) VALUES
 (8914,true,now() + interval '1 hour'),
 (8915,true,now() + interval '1 hour');
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
    op uuid := '89110000-0000-4000-8000-000000000001';
    merch uuid := '89120000-0000-4000-8000-000000000001';
    cust uuid := '89130000-0000-4000-8000-000000000001';
    cap1 uuid := '89140000-0000-4000-8000-000000000001';
    cap2 uuid := '89150000-0000-4000-8000-000000000001';
    city_id bigint;
    area_id bigint;
    target_store bigint;
    item_id bigint;
    ord_id bigint;
    rev bigint;
    board_row RECORD;
BEGIN
    city_id := geography.create_city(op,'YE','تعز');
    area_id := geography.create_service_area(op,city_id,'المظفر');
    target_store := merchants.create_draft(merch,'89120000-0000-4000-8000-000000000002','متجر الخصوصية');
    ASSERT merchants.save_draft(merch,target_store,1,'متجر الخصوصية','تعز','شارع جمال','بقالة','submitted') = 2;
    ASSERT merchants.review_submission(op,target_store,2,'publish','') = 3;
    rev := merchants.set_store_availability(merch,target_store,1,true,'',true,true,next_service_area_ids => ARRAY[area_id]::bigint[]);
    ASSERT rev = 2;
    ASSERT fulfillment.set_store_captain(merch,target_store,8914,true) = 8914;
    ASSERT fulfillment.set_store_captain(merch,target_store,8915,true) = 8915;

    item_id := catalog.create_item(merch,target_store,'89120000-0000-4000-8000-000000000003','صنف توصيل','حبة',250,'YER',5,true);
    ASSERT item_id > 0;

    ord_id := commerce.create_order(cust,target_store,'89130000-0000-4000-8000-000000000010',ARRAY[item_id]::bigint[],ARRAY[1],'delivery',area_id,'حي الروضة مبنى 4','سالم');
    ASSERT ord_id > 0;
    ASSERT finance.credit_customer_wallet(op,8913,'89110000-0000-4000-8000-000000000010',1000,'YER') > 0;
    ASSERT commerce.transition_store_order(merch,target_store,ord_id,1,'accept') = 2;
    ASSERT commerce.transition_store_order(merch,target_store,ord_id,2,'mark_ready') = 3;
    ASSERT finance.hold_order_payment(cust,ord_id,'89130000-0000-4000-8000-000000000011') > 0;
    ASSERT fulfillment.act(cust,ord_id,3,'request',NULL) = 4;

    -- Offered stage exposes coarse city/area only; address and recipient remain NULL for all eligible Captains.
    FOR board_row IN SELECT * FROM fulfillment.captain_board WHERE order_id = ord_id LOOP
        ASSERT board_row.stage = 'offered';
        ASSERT board_row.delivery_service_area_id = area_id;
        ASSERT board_row.delivery_city_name = 'تعز';
        ASSERT board_row.delivery_service_area_name = 'المظفر';
        ASSERT board_row.delivery_address IS NULL;
        ASSERT board_row.recipient_name IS NULL;
    END LOOP;
    ASSERT (SELECT count(*) FROM fulfillment.captain_board WHERE order_id = ord_id) = 2;

    -- After claim, only the assigned Captain sees the full destination; the other Captain sees 0 rows.
    ASSERT fulfillment.act(cap1,ord_id,4,'claim',NULL) = 5;
    SELECT * INTO board_row FROM fulfillment.captain_board WHERE order_id = ord_id AND provider_subject = cap1;
    ASSERT FOUND AND board_row.stage = 'assigned' AND board_row.delivery_address = 'حي الروضة مبنى 4' AND board_row.recipient_name = 'سالم';
    ASSERT NOT EXISTS (SELECT FROM fulfillment.captain_board WHERE order_id = ord_id AND provider_subject = cap2);

    -- Authorize and pickup preserve full destination only for cap1.
    ASSERT commerce.transition_store_order(merch,target_store,ord_id,5,'authorize') = 6;
    SELECT * INTO board_row FROM fulfillment.captain_board WHERE order_id = ord_id AND provider_subject = cap1;
    ASSERT FOUND AND board_row.stage = 'authorized' AND board_row.delivery_address = 'حي الروضة مبنى 4' AND board_row.recipient_name = 'سالم';

    -- Reoffer before pickup immediately hides private destination again.
    ASSERT commerce.transition_store_order(merch,target_store,ord_id,6,'reoffer') = 7;
    FOR board_row IN SELECT * FROM fulfillment.captain_board WHERE order_id = ord_id LOOP
        ASSERT board_row.stage = 'offered';
        ASSERT board_row.delivery_service_area_id = area_id;
        ASSERT board_row.delivery_address IS NULL;
        ASSERT board_row.recipient_name IS NULL;
    END LOOP;
    ASSERT (SELECT count(*) FROM fulfillment.captain_board WHERE order_id = ord_id) = 2;
END;
$$;
ROLLBACK;
