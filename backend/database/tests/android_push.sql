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
    city_id bigint;
    area_id bigint;
    target_store bigint;
    item_id bigint;
    bthwani_order bigint;
    store_order bigint;
    proof text;
    reviewed jsonb;
    legacy jsonb;
    platform_cap uuid := '89950000-0000-4000-8000-000000000001';
    job record;
    msg jsonb;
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
    ASSERT notifications.register_android(cust,'89930000-0000-4000-8000-000000000030','customer','customer_token_1234567890')=200;
    ASSERT notifications.register_android(merch,'89920000-0000-4000-8000-000000000030','merchant','merchant_token_1234567890')=200;
    ASSERT notifications.register_android(cust,'89920000-0000-4000-8000-000000000030','customer','other_token_1234567890')=409;
    ASSERT notifications.register_android(cust,'89930000-0000-4000-8000-000000000031','merchant','wrong_role_token_1234567890')=404;
    msg := commerce.send_order_message(cust,bthwani_order,NULL,'89930000-0000-4000-8000-000000000032','رسالة اختبار');
    ASSERT msg->>'id' IS NOT NULL;
    SELECT * INTO STRICT job FROM notifications.claim_android('89910000-0000-4000-8000-000000000033');
    ASSERT job.token='merchant_token_1234567890' AND job.attempts=1;
    IF to_regprocedure('notifications.authorize_android(bigint,uuid,text)') IS NOT NULL THEN
      ASSERT notifications.authorize_android(job.job_id,'89910000-0000-4000-8000-000000000033',job.token);
      ASSERT NOT notifications.authorize_android(job.job_id,'89910000-0000-4000-8000-000000000034',job.token);
    END IF;
    ASSERT notifications.register_android(merch,'89920000-0000-4000-8000-000000000030','merchant','merchant_token_1234567890')=200;
    ASSERT NOT EXISTS(SELECT FROM notifications.claim_android('89910000-0000-4000-8000-000000000034'));
    PERFORM notifications.finish_android(job.job_id,'89910000-0000-4000-8000-000000000033',job.token,'retry');
    ASSERT NOT EXISTS(SELECT FROM notifications.claim_android('89910000-0000-4000-8000-000000000034'));
    ASSERT notifications.remove_android(cust,'89920000-0000-4000-8000-000000000030')=200;
    ASSERT notifications.remove_android(merch,'89920000-0000-4000-8000-000000000030')=200;
    IF to_regprocedure('notifications.authorize_android(bigint,uuid,text)') IS NOT NULL THEN
      ASSERT NOT notifications.authorize_android(job.job_id,'89910000-0000-4000-8000-000000000033',job.token);
    END IF;
    ASSERT NOT EXISTS(SELECT FROM notifications.claim_android('89910000-0000-4000-8000-000000000034'));
    ASSERT notifications.register_android(platform_cap,'89950000-0000-4000-8000-000000000030','captain','captain_token_1234567890')=200;
    ASSERT finance.hold_order_payment(cust,bthwani_order,'89930000-0000-4000-8000-000000000011')>0;
    ASSERT commerce.transition_store_order(merch,target_store,bthwani_order,1,'accept')=2;
    ASSERT commerce.transition_store_order(merch,target_store,bthwani_order,2,'mark_ready')=3;
    ASSERT fulfillment.act(cust,bthwani_order,3,'request',NULL)=4;
    SELECT * INTO STRICT job FROM notifications.claim_android('89910000-0000-4000-8000-000000000035');
    ASSERT job.token='captain_token_1234567890';
    PERFORM notifications.finish_android(job.job_id,'89910000-0000-4000-8000-000000000035',job.token,'sent');
    ASSERT NOT EXISTS(SELECT FROM notifications.claim_android('89910000-0000-4000-8000-000000000036'));

    -- Stale lease fencing and invalid-token rotation protection.
    ASSERT notifications.register_android(merch,'89920000-0000-4000-8000-000000000030','merchant','merchant_token_rotated_1234')=200;
    msg := commerce.send_order_message(cust,bthwani_order,NULL,'89930000-0000-4000-8000-000000000041','رسالة ثالثة');
    ASSERT msg->>'id' IS NOT NULL;
    SELECT * INTO STRICT job FROM notifications.claim_android('89910000-0000-4000-8000-000000000042');
    ASSERT job.token='merchant_token_rotated_1234';
    IF to_regprocedure('notifications.authorize_android(bigint,uuid,text)') IS NOT NULL THEN
      ASSERT notifications.authorize_android(job.job_id,'89910000-0000-4000-8000-000000000042',job.token);
      ASSERT notifications.register_android(merch,'89920000-0000-4000-8000-000000000030','merchant','merchant_token_rotated_again')=200;
      ASSERT NOT notifications.authorize_android(job.job_id,'89910000-0000-4000-8000-000000000042',job.token);
      ASSERT notifications.register_android(merch,'89920000-0000-4000-8000-000000000030','merchant','merchant_token_rotated_1234')=200;
    END IF;
    -- Wrong lease must not finish or delete the active device.
    PERFORM notifications.finish_android(job.job_id,'89910000-0000-4000-8000-000000000099',job.token,'invalid');
    -- Invalid outcome for a previous token must not delete the rotated token.
    PERFORM notifications.finish_android(job.job_id,'89910000-0000-4000-8000-000000000042','merchant_token_1234567890','invalid');
    -- Refreshing the job after invalid old token keeps the rotated device registered.
    msg := commerce.send_order_message(cust,bthwani_order,NULL,'89930000-0000-4000-8000-000000000043','رسالة رابعة');
    ASSERT msg->>'id' IS NOT NULL;
    SELECT * INTO STRICT job FROM notifications.claim_android('89910000-0000-4000-8000-000000000044');
    ASSERT job.token='merchant_token_rotated_1234';
    -- Matching invalid token removes the device and drops queued delivery.
    PERFORM notifications.finish_android(job.job_id,'89910000-0000-4000-8000-000000000044',job.token,'invalid');
    ASSERT NOT EXISTS(SELECT FROM notifications.claim_android('89910000-0000-4000-8000-000000000045'));
    -- Re-registering with the same token for another account must not inherit queued events.
    ASSERT notifications.register_android(merch,'89920000-0000-4000-8000-000000000030','merchant','shared_device_token_123456')=200;
    msg := commerce.send_order_message(cust,bthwani_order,NULL,'89930000-0000-4000-8000-000000000046','رسالة قبل التبديل');
    ASSERT msg->>'id' IS NOT NULL;
    ASSERT notifications.register_android(cust,'89930000-0000-4000-8000-000000000047','customer','shared_device_token_123456')=200;
    ASSERT NOT EXISTS(SELECT FROM notifications.claim_android('89910000-0000-4000-8000-000000000048'));
END;
$$;
RESET ROLE;
DO $$
DECLARE
    job record;
    message_id bigint;
    installation uuid := '89920000-0000-4000-8000-000000000050';
    lease uuid := '89910000-0000-4000-8000-000000000051';
    retry_lease uuid := '89910000-0000-4000-8000-000000000053';
BEGIN
    -- The historical v96 fixture also runs before dispatch fencing exists.
    IF to_regprocedure('notifications.authorize_android(bigint,uuid,text)') IS NULL THEN
      RETURN;
    END IF;
    ASSERT notifications.register_android('89920000-0000-4000-8000-000000000001',
      installation,'merchant','merchant_dispatch_token_12345')=200;
    SELECT m.id INTO STRICT message_id FROM commerce.order_messages m
      JOIN commerce.orders o ON o.id=m.order_id
      WHERE o.customer_person_id=8993 AND m.sender_role='customer' ORDER BY m.id LIMIT 1;
    INSERT INTO notifications.order_push_queue(installation_id,message_id) VALUES(installation,message_id);
    SELECT * INTO STRICT job FROM notifications.claim_android(lease);
    ASSERT notifications.authorize_android(job.job_id,lease,job.token);
    UPDATE identity.store_access_grants SET revoked_at=clock_timestamp()
      WHERE person_id=8992 AND revoked_at IS NULL;
    ASSERT NOT notifications.authorize_android(job.job_id,lease,job.token);
    UPDATE identity.store_access_grants SET revoked_at=NULL WHERE person_id=8992;
    ASSERT notifications.authorize_android(job.job_id,lease,job.token);
    UPDATE notifications.order_push_queue SET lease_until=clock_timestamp()-interval '1 second',attempts=5
      WHERE id=job.job_id;
    ASSERT NOT notifications.authorize_android(job.job_id,lease,job.token);
    ASSERT NOT EXISTS(SELECT FROM notifications.claim_android('89910000-0000-4000-8000-000000000052'));
    ASSERT NOT EXISTS(SELECT FROM notifications.order_push_queue WHERE id=job.job_id);

    -- A failed send keeps the same job identity, waits before retrying, and
    -- ignores a stale worker. Exhaustion retires the job without claiming delivery.
    INSERT INTO notifications.order_push_queue(installation_id,message_id) VALUES(installation,message_id);
    SELECT * INTO STRICT job FROM notifications.claim_android(lease);
    PERFORM notifications.finish_android(job.job_id,lease,job.token,'retry');
    ASSERT EXISTS(SELECT FROM notifications.order_push_queue WHERE id=job.job_id
      AND attempts=1 AND lease_id IS NULL AND available_at>clock_timestamp());
    ASSERT NOT EXISTS(SELECT FROM notifications.claim_android(retry_lease));
    UPDATE notifications.order_push_queue SET available_at=clock_timestamp()-interval '1 second'
      WHERE id=job.job_id;
    SELECT * INTO STRICT job FROM notifications.claim_android(retry_lease);
    ASSERT job.attempts=2;
    PERFORM notifications.finish_android(job.job_id,lease,job.token,'sent');
    ASSERT notifications.authorize_android(job.job_id,retry_lease,job.token);
    UPDATE notifications.order_push_queue SET attempts=5 WHERE id=job.job_id;
    PERFORM notifications.finish_android(job.job_id,retry_lease,job.token,'retry');
    ASSERT NOT EXISTS(SELECT FROM notifications.order_push_queue WHERE id=job.job_id);
END;
$$;
ROLLBACK;
