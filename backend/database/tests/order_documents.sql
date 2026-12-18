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
    reviewed := commerce.send_order_document(cust,bthwani_order,NULL,'89930000-0000-4000-8000-000000000020',
        convert_to('%PDF-1.7 synthetic %%EOF','UTF8'));
    ASSERT reviewed->>'document'='true';
    ASSERT commerce.send_order_document(cust,bthwani_order,NULL,'89930000-0000-4000-8000-000000000020',
        convert_to('%PDF-1.7 synthetic %%EOF','UTF8'))=reviewed;
    ASSERT commerce.send_order_document(cust,bthwani_order,NULL,'89930000-0000-4000-8000-000000000020',
        convert_to('%PDF-1.7 different %%EOF','UTF8'))='409'::jsonb;
    ASSERT commerce.read_order_document(cust,bthwani_order,NULL,(reviewed->>'id')::bigint)->>'base64'
        =encode(convert_to('%PDF-1.7 synthetic %%EOF','UTF8'),'base64');
    ASSERT commerce.read_order_document(merch,bthwani_order,NULL,(reviewed->>'id')::bigint)='404'::jsonb;
    ASSERT commerce.read_order_document(merch,bthwani_order,target_store,(reviewed->>'id')::bigint)->>'base64' IS NOT NULL;
    ASSERT commerce.read_order_document(cust,bthwani_order+1,NULL,(reviewed->>'id')::bigint)='404'::jsonb;
    ASSERT commerce.read_order_messages(cust,bthwani_order,NULL,NULL)->'items'->0->>'document'='true';
    ASSERT commerce.send_order_document(merch,bthwani_order,target_store,'89920000-0000-4000-8000-000000000021',
        convert_to('invalid document','UTF8'))='400'::jsonb;
    ASSERT commerce.send_order_document(merch,bthwani_order,target_store,'89920000-0000-4000-8000-000000000021',
        convert_to('%PDF-1.7 synthetic %%EOF','UTF8'))->>'document'='true';
END;
$$;
ROLLBACK;
