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
    second_item bigint;
    image_bytes bytea:=decode('ffd8ff000102030405060708090a0b0c','hex');
    image_hash text;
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



    image_hash:=encode(sha256(image_bytes),'hex');
    ASSERT catalog.owner_image(cust,target_store,item_id) IS NULL;
    ASSERT catalog.set_owner_image(cust,target_store,item_id,'',image_bytes)=404;
    ASSERT catalog.set_owner_image(merch,target_store,item_id,'',decode('010203','hex'))=400;
    ASSERT catalog.set_owner_image(merch,target_store,item_id,'',image_bytes)=200;
    ASSERT catalog.set_owner_image(merch,target_store,item_id,'',image_bytes)=200;
    ASSERT catalog.owner_image(merch,target_store,item_id)=image_bytes;
    ASSERT catalog.public_item_image(target_store,item_id,image_hash)=image_bytes;
    ASSERT catalog.public_item_image(target_store,item_id,repeat('0',64)) IS NULL;
    ASSERT jsonb_array_length(catalog.public_item_images(target_store))=1;
    ASSERT catalog.set_owner_image(merch,target_store,item_id,repeat('0',64),decode('','hex'))=409;
    ASSERT catalog.set_owner_image(merch,target_store,item_id,image_hash,decode('','hex'))=200;
    ASSERT catalog.public_item_image(target_store,item_id,image_hash) IS NULL;
END;
$$;
ROLLBACK;
