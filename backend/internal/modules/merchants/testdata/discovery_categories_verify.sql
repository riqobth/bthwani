-- Exercise Operator-managed discovery categories in an isolated transaction.
BEGIN;
INSERT INTO identity.people(id) VALUES (904001);
INSERT INTO identity.identity_links(provider_subject,person_id)
VALUES ('00000000-0000-4000-8000-000000904001',904001);
INSERT INTO operators.operators(id,person_id,state) VALUES (904001,904001,'active');

DO $test$
DECLARE
    actor uuid := '00000000-0000-4000-8000-000000904001';
    request_key uuid := '00000000-0000-4000-8000-000000904002';
    payload jsonb := '{"nameAr":"فئة تجريبية","destination":"stores","icon":"grid","sortOrder":10,"active":true}';
    created jsonb;
    updated jsonb;
    reservation_category jsonb;
    reservation_child jsonb;
    store_category jsonb;
    assigned jsonb;
    cleared jsonb;
    store_revision bigint;
    storefront_category bigint;
BEGIN
    IF merchants.manage_discovery_category('00000000-0000-4000-8000-000000904099',0,request_key,NULL,payload) IS NOT NULL THEN
        RAISE EXCEPTION 'Unauthorized discovery category creation was allowed';
    END IF;
    created := merchants.manage_discovery_category(actor,0,request_key,NULL,payload);
    IF jsonb_typeof(created) IS DISTINCT FROM 'object' OR created->>'revision' IS DISTINCT FROM '1'
       OR merchants.manage_discovery_category(actor,0,request_key,NULL,payload) IS DISTINCT FROM created THEN
        RAISE EXCEPTION 'Discovery category creation or replay failed';
    END IF;
    IF merchants.manage_discovery_category(actor,0,request_key,NULL,payload || '{"nameAr":"اسم مختلف"}') <> '409'::jsonb THEN
        RAISE EXCEPTION 'Conflicting discovery category replay was accepted';
    END IF;
    updated := merchants.manage_discovery_category(actor,(created->>'id')::bigint,NULL,1,
        payload || '{"active":false}');
    IF updated->>'revision' IS DISTINCT FROM '2' OR updated->>'active' IS DISTINCT FROM 'false'
       OR merchants.manage_discovery_category(actor,(created->>'id')::bigint,NULL,1,payload) <> '409'::jsonb THEN
        RAISE EXCEPTION 'Discovery category revision or retirement failed';
    END IF;
    IF merchants.discovery_category_page(NULL,false) <> '[]'::jsonb
       OR (SELECT count(*) FROM merchants.discovery_category_events WHERE category_id=(created->>'id')::bigint) <> 2 THEN
        RAISE EXCEPTION 'Discovery category visibility or audit failed';
    END IF;

    reservation_category := merchants.manage_discovery_category(actor,0,
        '00000000-0000-4000-8000-000000904003',NULL,
        '{"nameAr":"حجوزات تجريبية","destination":"reservations","icon":"tag","sortOrder":20,"active":true}');
    IF jsonb_typeof(reservation_category) IS DISTINCT FROM 'object'
       OR reservation_category->>'destination' IS DISTINCT FROM 'reservations' THEN
        RAISE EXCEPTION 'Reservation discovery category creation failed';
    END IF;
    reservation_child := merchants.manage_discovery_category(actor,0,
        '00000000-0000-4000-8000-000000904005',NULL,
        jsonb_build_object('nameAr','إقامة تجريبية','destination','reservations','icon','home','sortOrder',22,'active',true,
            'parentId',(reservation_category->>'id')::bigint));
    IF jsonb_typeof(reservation_child) IS DISTINCT FROM 'object'
       OR reservation_child->>'parentId' IS DISTINCT FROM reservation_category->>'id' THEN
        RAISE EXCEPTION 'Reservation child category creation failed';
    END IF;
    IF merchants.manage_discovery_category(actor,0,'00000000-0000-4000-8000-000000904006',NULL,
       jsonb_build_object('nameAr','nested','destination','reservations','icon','home','sortOrder',23,'active',true,
           'parentId',(reservation_child->>'id')::bigint)) <> '400'::jsonb OR
       merchants.manage_discovery_category(actor,0,'00000000-0000-4000-8000-000000904007',NULL,
       jsonb_build_object('nameAr','cross destination','destination','stores','icon','grid','sortOrder',24,'active',true,
           'parentId',(reservation_category->>'id')::bigint)) <> '400'::jsonb THEN
        RAISE EXCEPTION 'Invalid nested or cross-destination category parent was accepted';
    END IF;
    store_category := merchants.manage_discovery_category(actor,0,
        '00000000-0000-4000-8000-000000904004',NULL,
        '{"nameAr":"متاجر تجريبية","destination":"stores","icon":"grid","sortOrder":21,"active":true}');
    IF jsonb_typeof(store_category) IS DISTINCT FROM 'object' THEN
        RAISE EXCEPTION 'Store discovery category creation failed';
    END IF;
    IF NOT EXISTS (SELECT FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) AS item
        WHERE item->>'id'=store_category->>'id')
       OR NOT EXISTS (SELECT FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) AS item
        WHERE item->>'id'=reservation_category->>'id')
       OR NOT EXISTS (SELECT FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) AS item
        WHERE item->>'id'=reservation_child->>'id' AND item->>'parentId'=reservation_category->>'id')
       OR EXISTS (SELECT FROM jsonb_array_elements(merchants.discovery_category_page(NULL,false)) AS item
        WHERE item->>'id'=created->>'id') THEN
        RAISE EXCEPTION 'Public discovery did not expose only active categories with valid parentage';
    END IF;
    INSERT INTO identity.people(id) VALUES(904010);
    INSERT INTO merchants.merchants(id,person_id,state) VALUES(904010,904010,'active');
    INSERT INTO merchants.stores(id,name) VALUES(904010,'متجر اختبار الحجز');
    INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES(904010,904010);
    INSERT INTO merchants.store_drafts(store_id,request_id,original_name,city,address,stage,revision,published_at,category_id)
    VALUES(904010,'00000000-0000-4000-8000-000000904010','متجر اختبار الحجز','صنعاء','شارع الاختبار',
        'published',7,clock_timestamp(),(store_category->>'id')::bigint);
    IF merchants.assign_store_reservation_category(actor,904010,0,(store_category->>'id')::bigint) <> '409'::jsonb THEN
        RAISE EXCEPTION 'A non-reservation category was accepted for reservation eligibility';
    END IF;
    assigned := merchants.assign_store_reservation_category(actor,904010,0,(reservation_category->>'id')::bigint);
    IF assigned->>'revision' IS DISTINCT FROM '1'
       OR assigned->>'categoryId' IS DISTINCT FROM reservation_category->>'id' THEN
        RAISE EXCEPTION 'Separate reservation category assignment failed';
    END IF;
    SELECT revision,category_id INTO store_revision,storefront_category
    FROM merchants.store_drafts WHERE store_id=904010;
    IF store_revision<>7 OR storefront_category<>(store_category->>'id')::bigint THEN
        RAISE EXCEPTION 'Reservation category assignment changed the Store category or publication revision';
    END IF;
    IF merchants.manage_discovery_category(actor,(reservation_category->>'id')::bigint,NULL,1,
        '{"nameAr":"حجوزات تجريبية","destination":"stores","icon":"tag","sortOrder":20,"active":true}') <> '409'::jsonb THEN
        RAISE EXCEPTION 'An assigned reservation category changed destination';
    END IF;
    updated := merchants.manage_discovery_category(actor,(reservation_category->>'id')::bigint,NULL,1,
        '{"nameAr":"حجوزات تجريبية","destination":"reservations","icon":"tag","sortOrder":20,"active":false}');
    IF updated->>'active' IS DISTINCT FROM 'false' OR NOT EXISTS (
        SELECT FROM merchants.store_reservation_categories WHERE store_id=904010 AND category_id=(reservation_category->>'id')::bigint
    ) THEN
        RAISE EXCEPTION 'Reservation category deactivation removed its assignment';
    END IF;
    IF merchants.assign_store_reservation_category(actor,904010,0,(reservation_category->>'id')::bigint) <> '409'::jsonb THEN
        RAISE EXCEPTION 'Stale reservation category assignment was accepted';
    END IF;
    cleared := merchants.assign_store_reservation_category(actor,904010,1,NULL);
    IF cleared->>'revision' IS DISTINCT FROM '2' OR cleared->'categoryId' IS DISTINCT FROM 'null'::jsonb THEN
        RAISE EXCEPTION 'Reservation category clear failed';
    END IF;
    IF NOT EXISTS(
        SELECT FROM jsonb_array_elements(merchants.store_reservation_category_assignments(actor,904009)) AS item
        WHERE item->>'id'='904010' AND item->'categoryId'='null'::jsonb AND item->>'revision'='2'
    ) THEN
        RAISE EXCEPTION 'Cleared reservation category is still assigned';
    END IF;
    IF merchants.store_reservation_category_assignments('00000000-0000-4000-8000-000000904099',0) IS NOT NULL THEN
        RAISE EXCEPTION 'Unauthorized reservation category list was allowed';
    END IF;
    -- Booking-only published stores use their primary category and must not appear as secondary assignment candidates.
    INSERT INTO identity.people(id) VALUES(904011);
    INSERT INTO merchants.merchants(id,person_id,state) VALUES(904011,904011,'active');
    INSERT INTO merchants.stores(id,name) VALUES(904011,'شاليه اختباري');
    INSERT INTO merchants.store_owners(store_id,merchant_id) VALUES(904011,904011);
    INSERT INTO merchants.store_drafts(store_id,request_id,original_name,city,address,stage,revision,published_at,category_id)
    VALUES(904011,'00000000-0000-4000-8000-000000904011','شاليه اختباري','صنعاء','شارع الاختبار',
        'published',3,clock_timestamp(),(reservation_category->>'id')::bigint);
    IF EXISTS(
        SELECT FROM jsonb_array_elements(merchants.store_reservation_category_assignments(actor,904009)) AS item
        WHERE item->>'id'='904011'
    ) THEN
        RAISE EXCEPTION 'Booking-only store appeared in secondary reservation category assignment list';
    END IF;
    IF EXISTS(SELECT FROM merchants.discoverable_stores WHERE id=904011) THEN
        RAISE EXCEPTION 'Booking-only store appeared in shopping discoverable_stores';
    END IF;
    SELECT revision,category_id INTO store_revision,storefront_category
    FROM merchants.store_drafts WHERE store_id=904010;
    IF store_revision<>7 OR storefront_category<>(store_category->>'id')::bigint THEN
        RAISE EXCEPTION 'Reservation category clear changed the Store category or publication revision';
    END IF;
END;
$test$;
ROLLBACK;
