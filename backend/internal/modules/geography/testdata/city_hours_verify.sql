-- Run against the disposable database after the synthetic identity fixture.
BEGIN;
SET LOCAL ROLE scope_runtime;
DO $verify$
DECLARE
    operator_subject uuid := '00000000-0000-4000-8000-000000000101';
    customer_subject uuid := '00000000-0000-4000-8000-000000000102';
    city bigint;
    empty_hours jsonb := '[[],[],[],[],[],[],[]]';
    first_hours jsonb := '[[{"opensAt":"08:00","closesAt":"17:00"}],[],[],[],[],[],[]]';
    other_hours jsonb := '[[{"opensAt":"09:00","closesAt":"18:00"}],[],[],[],[],[],[]]';
BEGIN
    IF has_table_privilege(current_user,'geography.city_operating_hours','SELECT,INSERT,UPDATE,DELETE') THEN
        RAISE EXCEPTION 'Runtime has direct schedule table access';
    END IF;
    city := geography.create_city(operator_subject,'YE','Synthetic hours verification');
    IF city <= 0 THEN RAISE EXCEPTION 'City creation failed: %',city; END IF;
    IF geography.set_city_operating_hours(customer_subject,city,true,first_hours,1) <> -2 OR
       geography.set_city_operating_hours(operator_subject,city,true,'[]',1) <> -1 OR
       geography.set_city_operating_hours(operator_subject,city,true,first_hours,3) <> -4 THEN
        RAISE EXCEPTION 'Schedule authorization or validation failed';
    END IF;
    IF NOT EXISTS (SELECT FROM geography.public_cities WHERE id=city AND country_code='YE' AND name='Synthetic hours verification') THEN
        RAISE EXCEPTION 'Active public city read failed';
    END IF;
    IF geography.set_city_operating_hours(operator_subject,city,true,first_hours,1) <> 2
        THEN RAISE EXCEPTION 'Initial schedule update failed'; END IF;
    IF geography.set_city_operating_hours(operator_subject,city,true,first_hours,1) <> 2
        THEN RAISE EXCEPTION 'Schedule retry failed'; END IF;
    IF geography.set_city_operating_hours(operator_subject,city,true,other_hours,1) <> -4 OR
       geography.set_city_operating_hours(operator_subject,city,true,other_hours,NULL) <> -4
        THEN RAISE EXCEPTION 'Unversioned or stale schedule update was accepted'; END IF;
    IF geography.set_city_operating_hours(operator_subject,city,true,other_hours,2) <> 3
        THEN RAISE EXCEPTION 'Versioned schedule update failed'; END IF;
    IF NOT EXISTS (SELECT FROM geography.public_city_operating_hours
                   WHERE city_id=city AND schedule_enabled AND weekly_hours=other_hours AND revision=3) THEN
        RAISE EXCEPTION 'Schedule readback failed';
    END IF;
    IF geography.set_city_operating_hours(operator_subject,city,false,empty_hours,2) <> -4 THEN
        RAISE EXCEPTION 'Stale schedule update was accepted';
    END IF;
    IF geography.update_city(operator_subject,city,1,'YE','Synthetic hours verification',false) <> 2 THEN
        RAISE EXCEPTION 'City deactivation failed';
    END IF;
    IF EXISTS (SELECT FROM geography.public_cities WHERE id=city) THEN
        RAISE EXCEPTION 'Inactive city remained in public city discovery';
    END IF;
END;
$verify$;
ROLLBACK;
