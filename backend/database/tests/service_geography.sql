\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
INSERT INTO identity.people(id) VALUES (8701),(8702);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('87010000-0000-4000-8000-000000000001',8701),
 ('87020000-0000-4000-8000-000000000001',8702);
INSERT INTO operators.operators(id,person_id,state) VALUES (8701,8701,'active');
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE city bigint; area bigint;
BEGIN
    ASSERT NOT has_table_privilege('geography.cities','SELECT,INSERT,UPDATE,DELETE');
    ASSERT NOT has_table_privilege('geography.service_areas','SELECT,INSERT,UPDATE,DELETE');
    ASSERT geography.create_city('87020000-0000-4000-8000-000000000001','YE','مدينة اختبار')=-2;
    ASSERT geography.create_city('87010000-0000-4000-8000-000000000001','YEM','مدينة اختبار')=-1;
    city:=geography.create_city('87010000-0000-4000-8000-000000000001','YE','عدن');
    ASSERT city>0;
    ASSERT geography.create_city('87010000-0000-4000-8000-000000000001','YE','عدن')=-3;
    area:=geography.create_service_area('87010000-0000-4000-8000-000000000001',city,'المعلا');
    ASSERT area>0;
    ASSERT geography.create_service_area('87010000-0000-4000-8000-000000000001',city,'المعلا')=-3;
    ASSERT geography.create_service_area('87010000-0000-4000-8000-000000000001',999999,'منطقة غير موجودة')=0;
    ASSERT geography.update_service_area('87010000-0000-4000-8000-000000000001',area,2,'المعلا',false)=-4;
    ASSERT geography.update_service_area('87010000-0000-4000-8000-000000000001',area,1,'المعلا',false)=2;
    ASSERT geography.update_service_area('87010000-0000-4000-8000-000000000001',area,1,'المعلا',false)=2;
    ASSERT NOT EXISTS(SELECT FROM geography.active_service_areas WHERE service_area_id=area);
    ASSERT geography.update_service_area('87010000-0000-4000-8000-000000000001',area,2,'المعلا',true)=3;
    ASSERT geography.update_city('87010000-0000-4000-8000-000000000001',city,1,'YE','عدن',false)=2;
    ASSERT NOT EXISTS(SELECT FROM geography.active_service_areas WHERE service_area_id=area);
    ASSERT geography.update_city('87010000-0000-4000-8000-000000000001',city,2,'YE','عدن',true)=3;
    ASSERT (SELECT count(*) FROM geography.active_service_areas WHERE service_area_id=area)=1;
    ASSERT (SELECT count(*) FROM geography.operator_service_areas WHERE city_id=city AND service_area_id=area)=1;
    ASSERT geography.create_city('87010000-0000-4000-8000-000000000001','YE',repeat('x',101))=-1;
    ASSERT geography.create_city('87010000-0000-4000-8000-000000000001','ye','مدينة اختبار')=-1;
END;
$$;
RESET ROLE;
DO $$
BEGIN
    ASSERT (SELECT count(*) FROM geography.cities)=1;
    ASSERT (SELECT count(*) FROM geography.service_areas)=1;
END;
$$;
ROLLBACK;
