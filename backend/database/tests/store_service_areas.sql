\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
INSERT INTO identity.people(id) VALUES (8801),(8802);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('88010000-0000-4000-8000-000000000001',8801),
 ('88020000-0000-4000-8000-000000000001',8802);
INSERT INTO operators.operators(id,person_id,state) VALUES (8801,8801,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (8802,8802,'active');
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
    op uuid := '88010000-0000-4000-8000-000000000001';
    merch uuid := '88020000-0000-4000-8000-000000000001';
    city_id bigint;
    area_a bigint;
    area_b bigint;
    target_store_id bigint;
    rev bigint;
    areas jsonb;
BEGIN
    ASSERT NOT has_table_privilege('merchants.store_service_areas','SELECT,INSERT,UPDATE,DELETE');
    ASSERT NOT has_function_privilege('merchants.valid_service_area_ids(bigint[])','EXECUTE');

    city_id := geography.create_city(op,'YE','عدن');
    ASSERT city_id > 0;
    area_b := geography.create_service_area(op,city_id,'المنصورة');
    area_a := geography.create_service_area(op,city_id,'المعلا');
    ASSERT area_a > 0 AND area_b > 0;

    target_store_id := merchants.create_draft(merch,'88020000-0000-4000-8000-000000000002','متجر جغرافيا');
    ASSERT target_store_id > 0;
    ASSERT merchants.save_draft(merch,target_store_id,1,'متجر جغرافيا','عدن','الشارع الرئيسي','بقالة','submitted') = 2;
    ASSERT merchants.review_submission(op,target_store_id,2,'publish','') = 3;

    -- Invalid lists rejected with -3 without mutating revision.
    ASSERT merchants.set_store_availability(merch,target_store_id,1,true,'',true,true,next_service_area_ids => ARRAY[area_a,area_a]::bigint[]) = -3;
    ASSERT merchants.set_store_availability(merch,target_store_id,1,true,'',true,true,next_service_area_ids => ARRAY[0]::bigint[]) = -3;

    -- Missing or inactive area rejected with -4.
    ASSERT merchants.set_store_availability(merch,target_store_id,1,true,'',true,true,next_service_area_ids => ARRAY[999999]::bigint[]) = -4;
    ASSERT geography.update_service_area(op,area_b,1,'المنصورة',false) = 2;
    ASSERT merchants.set_store_availability(merch,target_store_id,1,true,'',true,true,next_service_area_ids => ARRAY[area_a,area_b]::bigint[]) = -4;
    ASSERT geography.update_service_area(op,area_b,2,'المنصورة',true) = 3;

    -- Assign both active areas; verify deterministic ordering in both owner and public views.
    rev := merchants.set_store_availability(merch,target_store_id,1,true,'',true,true,next_service_area_ids => ARRAY[area_b,area_a]::bigint[]);
    ASSERT rev = 2;
    SELECT service_areas INTO areas FROM merchants.owner_availability oa WHERE oa.provider_subject = merch AND oa.store_id = target_store_id;
    ASSERT jsonb_array_length(areas) = 2;
    ASSERT areas -> 0 ->> 'serviceAreaName' = 'المعلا';
    ASSERT areas -> 1 ->> 'serviceAreaName' = 'المنصورة';
    ASSERT (SELECT ps.service_areas FROM merchants.published_stores ps WHERE ps.id = target_store_id) = areas;

    -- Saving unrelated availability preserves assigned areas.
    rev := merchants.set_store_availability(merch,target_store_id,rev,false,'استراحة',true,true);
    ASSERT rev = 3;
    ASSERT (SELECT jsonb_array_length(oa.service_areas) FROM merchants.owner_availability oa WHERE oa.provider_subject = merch AND oa.store_id = target_store_id) = 2;

    -- Operator deactivation hides the area immediately; reactivation restores it.
    ASSERT geography.update_service_area(op,area_a,1,'المعلا',false) = 2;
    ASSERT (SELECT jsonb_array_length(ps.service_areas) FROM merchants.published_stores ps WHERE ps.id = target_store_id) = 1;
    ASSERT (SELECT ps.service_areas -> 0 ->> 'serviceAreaName' FROM merchants.published_stores ps WHERE ps.id = target_store_id) = 'المنصورة';
    ASSERT geography.update_city(op,city_id,1,'YE','عدن',false) = 2;
    ASSERT (SELECT jsonb_array_length(ps.service_areas) FROM merchants.published_stores ps WHERE ps.id = target_store_id) = 0;
    ASSERT geography.update_city(op,city_id,2,'YE','عدن',true) = 3;
    ASSERT geography.update_service_area(op,area_a,2,'المعلا',true) = 3;
    ASSERT (SELECT jsonb_array_length(ps.service_areas) FROM merchants.published_stores ps WHERE ps.id = target_store_id) = 2;

    -- Explicit empty array clears assigned areas.
    rev := merchants.set_store_availability(merch,target_store_id,rev,true,'',true,true,next_service_area_ids => ARRAY[]::bigint[]);
    ASSERT rev = 4;
    ASSERT (SELECT oa.service_areas FROM merchants.owner_availability oa WHERE oa.provider_subject = merch AND oa.store_id = target_store_id) = '[]'::jsonb;
    ASSERT (SELECT ps.service_areas FROM merchants.published_stores ps WHERE ps.id = target_store_id) = '[]'::jsonb;
END;
$$;
RESET ROLE;
ROLLBACK;
