\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
INSERT INTO identity.people(id) VALUES (8901),(8902),(8903),(8904);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89010000-0000-4000-8000-000000000001',8901),
 ('89020000-0000-4000-8000-000000000001',8902),
 ('89030000-0000-4000-8000-000000000001',8903),
 ('89040000-0000-4000-8000-000000000001',8904);
INSERT INTO operators.operators(id,person_id,state) VALUES (8901,8901,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (8902,8902,'active');
INSERT INTO fulfillment.captains(person_id,active,available_until) VALUES (8904,true,now() + interval '1 hour');
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
    op uuid := '89010000-0000-4000-8000-000000000001';
    merch uuid := '89020000-0000-4000-8000-000000000001';
    cust uuid := '89030000-0000-4000-8000-000000000001';
    city_id bigint;
    area_assigned bigint;
    area_unassigned bigint;
    target_store bigint;
    paid_item bigint;
    free_item bigint;
    del_order bigint;
    pick_order bigint;
    blocked_delivery bigint;
    unaddressed_order bigint;
    courier uuid := '89040000-0000-4000-8000-000000000001';
    rev bigint;
    stock_before_null integer;
    balance_before_null bigint;
    attempt_key uuid := '89030000-0000-4000-8000-000000000016';
    base_intent jsonb;
    delivery_intent jsonb;
BEGIN
    city_id := geography.create_city(op,'YE','عدن للتسليم');
    area_assigned := geography.create_service_area(op,city_id,'خورمكسر');
    area_unassigned := geography.create_service_area(op,city_id,'صيرة');

    target_store := merchants.create_draft(merch,'89020000-0000-4000-8000-000000000002','متجر تسليم');
    ASSERT merchants.save_draft(merch,target_store,1,'متجر تسليم','عدن','الشارع العام','بقالة','submitted') = 2;
    ASSERT merchants.review_submission(op,target_store,2,'publish','') = 3;
    rev := merchants.set_store_availability(merch,target_store,1,true,'',true,true,next_service_area_ids => ARRAY[area_assigned]::bigint[]);
    ASSERT rev = 2;

    paid_item := catalog.create_item(merch,target_store,'89020000-0000-4000-8000-000000000003','صنف مدفوع','علبة',500,'YER',10,true);
    free_item := catalog.create_item(merch,target_store,'89020000-0000-4000-8000-000000000004','صنف مجاني','علبة',0,'YER',5,true);
    ASSERT paid_item > 0 AND free_item > 0;

    -- Invalid handover inputs fail with -2.
    ASSERT commerce.create_order(cust,target_store,'89030000-0000-4000-8000-000000000010',ARRAY[paid_item]::bigint[],ARRAY[1],'drone',NULL,NULL,NULL) = -2;
    ASSERT commerce.create_order(cust,target_store,'89030000-0000-4000-8000-000000000010',ARRAY[paid_item]::bigint[],ARRAY[1],'pickup',area_assigned,'شارع','مستلم') = -2;
    ASSERT commerce.create_order(cust,target_store,'89030000-0000-4000-8000-000000000010',ARRAY[paid_item]::bigint[],ARRAY[1],'delivery',NULL,'شارع','مستلم') = -2;

    -- Unassigned area, disabled delivery, deactivated area/city, and free delivery all fail with -6.
    ASSERT commerce.create_order(cust,target_store,'89030000-0000-4000-8000-000000000011',ARRAY[paid_item]::bigint[],ARRAY[1],'delivery',area_unassigned,'شارع البحار','أحمد') = -6;
    ASSERT commerce.create_order(cust,target_store,'89030000-0000-4000-8000-000000000011',ARRAY[free_item]::bigint[],ARRAY[1],'delivery',area_assigned,'شارع البحار','أحمد') = -6;
    rev := merchants.set_store_availability(merch,target_store,rev,true,'',true,false);
    ASSERT commerce.create_order(cust,target_store,'89030000-0000-4000-8000-000000000011',ARRAY[paid_item]::bigint[],ARRAY[1],'delivery',area_assigned,'شارع البحار','أحمد') = -6;
    rev := merchants.set_store_availability(merch,target_store,rev,true,'',true,true);
    ASSERT geography.update_service_area(op,area_assigned,1,'خورمكسر',false) = 2;
    ASSERT commerce.create_order(cust,target_store,'89030000-0000-4000-8000-000000000011',ARRAY[paid_item]::bigint[],ARRAY[1],'delivery',area_assigned,'شارع البحار','أحمد') = -6;
    ASSERT geography.update_service_area(op,area_assigned,2,'خورمكسر',true) = 3;

    -- Valid delivery order captures exact snapshot and supports exact replay only.
    del_order := commerce.create_order(cust,target_store,'89030000-0000-4000-8000-000000000012',ARRAY[paid_item]::bigint[],ARRAY[1],'delivery',area_assigned,'شارع البحار مبنى 3','أحمد علي');
    ASSERT del_order > 0;
    ASSERT commerce.create_order(cust,target_store,'89030000-0000-4000-8000-000000000012',ARRAY[paid_item]::bigint[],ARRAY[1],'delivery',area_assigned,'شارع البحار مبنى 3','أحمد علي') = del_order;
    ASSERT commerce.create_order(cust,target_store,'89030000-0000-4000-8000-000000000012',ARRAY[paid_item]::bigint[],ARRAY[1],'delivery',area_assigned,'عنوان آخر','أحمد علي') = -1;
    ASSERT commerce.create_order(cust,target_store,'89030000-0000-4000-8000-000000000012',ARRAY[paid_item]::bigint[],ARRAY[1],'pickup',NULL,NULL,NULL) = -1;

    blocked_delivery := commerce.create_order(cust,target_store,'89030000-0000-4000-8000-000000000015',ARRAY[paid_item]::bigint[],ARRAY[1],'delivery',area_assigned,'شارع المعلا','مستلم تجريبي');
    ASSERT blocked_delivery > 0;

    -- Operator renaming or deactivating the area preserves the order's historical snapshot.
    ASSERT geography.update_service_area(op,area_assigned,3,'خورمكسر المحدّث',false) = 4;
    ASSERT geography.update_city(op,city_id,1,'YE','عدن المحدّثة',false) = 2;
    ASSERT (SELECT handover_method = 'delivery' AND delivery_service_area_id = area_assigned AND
                   delivery_city_name = 'عدن للتسليم' AND delivery_service_area_name = 'خورمكسر' AND
                   delivery_address = 'شارع البحار مبنى 3' AND recipient_name = 'أحمد علي'
            FROM commerce.customer_orders WHERE provider_subject = cust AND id = del_order);
    ASSERT (SELECT handover_method = 'delivery' AND delivery_city_name = 'عدن للتسليم'
            FROM commerce.store_orders WHERE provider_subject = merch AND store_id = target_store AND id = del_order);

    -- Pickup order respects pickup_enabled.
    rev := merchants.set_store_availability(merch,target_store,rev,true,'',false,true);
    ASSERT commerce.create_order(cust,target_store,'89030000-0000-4000-8000-000000000013',ARRAY[paid_item]::bigint[],ARRAY[1]) = -6, 'legacy paid checkout cannot dispatch without a destination';
    ASSERT commerce.create_order(cust,target_store,'89030000-0000-4000-8000-000000000013',ARRAY[paid_item]::bigint[],ARRAY[1],'pickup',NULL,NULL,NULL) = -6;
    rev := merchants.set_store_availability(merch,target_store,rev,true,'',true,true);
    pick_order := commerce.create_order(cust,target_store,'89030000-0000-4000-8000-000000000013',ARRAY[paid_item]::bigint[],ARRAY[1],'pickup',NULL,NULL,NULL);
    ASSERT pick_order > 0;

    -- Handover consistency across fulfillment and walk-in completion.
    ASSERT finance.credit_customer_wallet(op,8903,'89010000-0000-4000-8000-000000000099',2000,'YER') > 0;
    ASSERT finance.hold_order_payment(cust,del_order,'89030000-0000-4000-8000-000000000021') > 0;
    ASSERT finance.hold_order_payment(cust,pick_order,'89030000-0000-4000-8000-000000000022') > 0;
    ASSERT commerce.transition_store_order(merch,target_store,del_order,1,'accept') = 2;
    ASSERT commerce.transition_store_order(merch,target_store,del_order,2,'mark_ready') = 3;
    ASSERT commerce.transition_store_order(merch,target_store,del_order,3,'complete') = -1;
    ASSERT commerce.transition_store_order(merch,target_store,pick_order,1,'accept') = 2;
    ASSERT commerce.transition_store_order(merch,target_store,pick_order,2,'mark_ready') = 3;
    ASSERT fulfillment.act(cust,del_order,3,'request',NULL) = -1, 'delivery still requires an eligible Captain';
    ASSERT finance.hold_order_payment(cust,blocked_delivery,'89030000-0000-4000-8000-000000000023') > 0;
    ASSERT commerce.transition_store_order(merch,target_store,blocked_delivery,1,'accept') = 2;
    ASSERT commerce.transition_store_order(merch,target_store,blocked_delivery,2,'mark_ready') = 3;
    ASSERT fulfillment.act(cust,blocked_delivery,3,'request',NULL) = -1, 'no Captain is available';
    ASSERT commerce.cancel_customer_order(merch,blocked_delivery,3) = 0, 'unrelated actor cannot cancel';
    ASSERT commerce.cancel_customer_order(cust,blocked_delivery,2) = -1, 'stale revision cannot release anything';
    SELECT stock_qty INTO STRICT stock_before_null FROM catalog.owner_items WHERE provider_subject=merch AND id=paid_item;
    SELECT balance_minor INTO STRICT balance_before_null FROM finance.customer_wallets WHERE provider_subject=cust AND currency='YER';
    ASSERT commerce.cancel_customer_order(cust,blocked_delivery,NULL) IS NOT DISTINCT FROM -1::bigint,
        'missing cancellation revision must be rejected';
    ASSERT (SELECT status='ready' AND revision=3 AND payment_status='held'
            FROM commerce.customer_orders WHERE provider_subject=cust AND id=blocked_delivery),
        'missing revision leaves the order and payment hold untouched';
    ASSERT (SELECT stock_qty=stock_before_null FROM catalog.owner_items WHERE provider_subject=merch AND id=paid_item),
        'missing revision leaves reserved stock untouched';
    ASSERT (SELECT balance_minor=balance_before_null FROM finance.customer_wallets WHERE provider_subject=cust AND currency='YER'),
        'missing revision leaves the wallet untouched';
    ASSERT commerce.cancel_customer_order(cust,blocked_delivery,3) = 4, 'ready delivery can release the original hold before assignment';
    ASSERT commerce.cancel_customer_order(cust,blocked_delivery,3) = 4, 'release replay has no duplicate effect';
    ASSERT (SELECT status='cancelled' AND payment_status='released' AND handover_method='delivery'
            FROM commerce.customer_orders WHERE provider_subject=cust AND id=blocked_delivery);
    ASSERT fulfillment.set_store_captain(merch,target_store,8904,true) = 8904;
    unaddressed_order := commerce.create_order(cust,target_store,'89030000-0000-4000-8000-000000000026',ARRAY[paid_item]::bigint[],ARRAY[1]);
    ASSERT unaddressed_order > 0;
    ASSERT finance.hold_order_payment(cust,unaddressed_order,'89030000-0000-4000-8000-000000000027') > 0;
    ASSERT commerce.transition_store_order(merch,target_store,unaddressed_order,1,'accept') = 2;
    ASSERT commerce.transition_store_order(merch,target_store,unaddressed_order,2,'mark_ready') = 3;
    ASSERT fulfillment.act(cust,unaddressed_order,3,'request',NULL) = -1, 'new unaddressed order cannot create a delivery offer';
    ASSERT (SELECT status='ready' AND revision=3 AND payment_status='held' AND delivery_status=''
            FROM commerce.customer_orders WHERE provider_subject=cust AND id=unaddressed_order);
    ASSERT commerce.cancel_customer_order(cust,unaddressed_order,3) = 4, 'unaddressed ready order can return its paid hold';
    ASSERT commerce.cancel_customer_order(cust,unaddressed_order,3) = 4;
    ASSERT (SELECT status='cancelled' AND payment_status='released'
            FROM commerce.customer_orders WHERE provider_subject=cust AND id=unaddressed_order);

    ASSERT fulfillment.act(cust,pick_order,3,'request',NULL) = -1, 'pickup cannot become delivery';

    rev := merchants.set_store_availability(merch,target_store,rev,true,'',false,true);
    ASSERT rev > 0;
    ASSERT commerce.create_order(cust,target_store,'89030000-0000-4000-8000-000000000014',ARRAY[paid_item]::bigint[],ARRAY[1],'pickup',NULL,NULL,NULL) = -6, 'disabled pickup blocks new reservations';
    ASSERT commerce.create_order(cust,target_store,'89030000-0000-4000-8000-000000000026',ARRAY[paid_item]::bigint[],ARRAY[1]) = unaddressed_order, 'existing legacy order still replays after pickup closes';
    ASSERT commerce.transition_store_order(merch,target_store,pick_order,3,'complete') = 4, 'committed paid pickup survives a later availability change';
    ASSERT commerce.transition_store_order(merch,target_store,pick_order,3,'complete') = 4, 'committed pickup completion safely replays';

    rev := merchants.set_store_availability(merch,target_store,rev,true,'',true,false);
    ASSERT rev > 0;
    ASSERT fulfillment.act(cust,del_order,3,'request',NULL) = 4, 'committed paid delivery survives a later availability change';
    ASSERT fulfillment.act(cust,del_order,3,'request',NULL) = 4, 'committed delivery request safely replays';
    base_intent := jsonb_build_object('requestId',attempt_key,'storeId',target_store,'items',
        jsonb_build_array(jsonb_build_object('itemId',paid_item,'quantity',1,'expected',
            jsonb_build_object('currency','YER','priceMinor',500,'title','صنف مدفوع','unit','علبة'))));
    delivery_intent := base_intent || jsonb_build_object('handoverMethod','delivery','deliveryDestination',
        jsonb_build_object('serviceAreaId',area_assigned,'address','شارع البحار','recipientName','أحمد'));
    ASSERT commerce.save_checkout_attempt(cust,attempt_key,delivery_intent)=1;
    ASSERT commerce.active_checkout_attempt(cust)=base_intent, 'rollback reader can decode the original attempt identity';
    ASSERT commerce.active_checkout_attempt(cust,true)=delivery_intent, 'current reader returns exact handover and destination';
    ASSERT commerce.guard_checkout_attempt(cust,attempt_key,base_intent)=-1, 'rollback cannot create an order without the committed handover';
    ASSERT commerce.guard_checkout_attempt(cust,attempt_key,delivery_intent)=1, 'current exact reviewed intent is unchanged';
    ASSERT commerce.active_checkout_attempt(merch)='null'::jsonb, 'projection does not cross owner boundary';
    ASSERT commerce.close_checkout_attempt(merch,attempt_key)=0, 'other actor cannot close the owned record';
    ASSERT commerce.close_checkout_attempt(cust,attempt_key)=1;
    ASSERT commerce.active_checkout_attempt(cust)='null'::jsonb;
    ASSERT commerce.guard_checkout_attempt(cust,attempt_key,delivery_intent)=-1, 'closed rollback attempt cannot revive a reservation';
    ASSERT commerce.cancel_customer_order(cust,del_order,4) = -1, 'an active offer must be withdrawn first';
    ASSERT fulfillment.act('89040000-0000-4000-8000-000000000001',del_order,4,'claim',NULL) = 5;
    ASSERT commerce.cancel_customer_order(cust,del_order,5) = -1, 'an assigned Captain blocks cancellation';
    ASSERT (SELECT status='ready' AND payment_status='held' FROM commerce.customer_orders WHERE provider_subject=cust AND id=del_order);
    ASSERT commerce.transition_store_order(merch,target_store,del_order,5,'authorize') = 6;
    ASSERT commerce.transition_store_order(cust,target_store,del_order,6,'reoffer') = 0, 'only Store may revoke pre-custody authorization';
    ASSERT commerce.transition_store_order(merch,target_store,del_order,6,'reoffer') = 7, 'Store can revoke pre-custody authorization and reoffer';
    ASSERT commerce.transition_store_order(merch,target_store,del_order,6,'reoffer') = 7, 'revocation retry has no additional effect';
    ASSERT fulfillment.act(courier,del_order,6,'pickup',NULL) = 0, 'superseded authorization cannot transfer custody';
    ASSERT fulfillment.act(courier,del_order,7,'claim',NULL) = 8;
    ASSERT commerce.transition_store_order(merch,target_store,del_order,8,'authorize') = 9;
    ASSERT fulfillment.act(courier,del_order,9,'pickup',NULL) = 10;
    ASSERT commerce.transition_store_order(merch,target_store,del_order,10,'reoffer') = -1, 'recorded custody cannot be revoked';
    ASSERT (SELECT status='ready' AND payment_status='held' AND delivery_status='picked_up'
            FROM commerce.customer_orders WHERE provider_subject=cust AND id=del_order);

END;
$$;
RESET ROLE;
DO $$
DECLARE cancelled_id bigint;
BEGIN
    SELECT id INTO STRICT cancelled_id FROM commerce.orders WHERE request_id='89030000-0000-4000-8000-000000000015';
    ASSERT (SELECT count(*) FROM finance.journal_entries WHERE reference_type='order_release' AND reference_id=cancelled_id)=1;
    ASSERT (SELECT count(*) FROM inventory.reservations WHERE order_id=cancelled_id AND state='released')=1;
END;
$$;
ROLLBACK;
