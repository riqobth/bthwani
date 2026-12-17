\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
INSERT INTO identity.people(id) VALUES (8971),(8972),(8973);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89710000-0000-4000-8000-000000000001',8971),
 ('89720000-0000-4000-8000-000000000001',8972),
 ('89730000-0000-4000-8000-000000000001',8973);
INSERT INTO operators.operators(id,person_id,state) VALUES (8971,8971,'active');
DO $$
BEGIN
    ASSERT NOT has_table_privilege('scope_runtime', 'geography.customer_addresses', 'SELECT,INSERT,UPDATE,DELETE');
    ASSERT has_table_privilege('scope_runtime', 'geography.customer_saved_addresses', 'SELECT');
END $$;
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
    op uuid := '89710000-0000-4000-8000-000000000001';
    cust1 uuid := '89720000-0000-4000-8000-000000000001';
    cust2 uuid := '89730000-0000-4000-8000-000000000001';
    city_id bigint;
    area1 bigint;
    area2 bigint;
    a1 bigint;
    a2 bigint;
    rev1 bigint;
    rev2 bigint;
    i integer;
    extra_id bigint;
BEGIN
    city_id := geography.create_city(op, 'YE', 'عدن');
    area1 := geography.create_service_area(op, city_id, 'كريتر');
    area2 := geography.create_service_area(op, city_id, 'خورمكسر');

    -- First address automatically becomes default even if make_default=false.
    a1 := geography.create_customer_address(cust1, 'المنزل', area1, 'شارع الملكة أروى', 'علي صالح', false);
    ASSERT a1 > 0;
    ASSERT (SELECT is_default FROM geography.customer_saved_addresses WHERE provider_subject = cust1 AND id = a1) = true;

    -- Second address as default swaps default away from first.
    a2 := geography.create_customer_address(cust1, 'العمل', area2, 'حي السفارات', 'علي صالح', true);
    ASSERT a2 > 0;
    ASSERT (SELECT is_default FROM geography.customer_saved_addresses WHERE provider_subject = cust1 AND id = a2) = true;
    ASSERT (SELECT is_default FROM geography.customer_saved_addresses WHERE provider_subject = cust1 AND id = a1) = false;

    -- Cross-person isolation: cust2 cannot update or delete cust1's address (returns 0).
    ASSERT geography.update_customer_address(cust2, a2, 1, 'اختراق', area2, 'عنوان', 'اسم', true) = 0;
    ASSERT geography.delete_customer_address(cust2, a2, 1) = 0;
    ASSERT (SELECT count(*) FROM geography.customer_saved_addresses WHERE provider_subject = cust2) = 0;

    -- Revision conflict returns -1.
    ASSERT geography.update_customer_address(cust1, a2, 99, 'العمل', area2, 'عنوان جديد', 'علي', true) = -1;

    -- Update succeeds and increments revision.
    rev2 := geography.update_customer_address(cust1, a2, 1, 'المكتب', area2, 'خورمكسر مبنى 5', 'علي صالح', true);
    ASSERT rev2 = 2;

    -- Deleting default address promotes remaining address a1 to default.
    ASSERT geography.delete_customer_address(cust1, a2, rev2) = 1;
    ASSERT (SELECT is_default FROM geography.customer_saved_addresses WHERE provider_subject = cust1 AND id = a1) = true;
    SELECT revision INTO rev1 FROM geography.customer_saved_addresses WHERE provider_subject = cust1 AND id = a1;

    -- Deactivating area1 rejects new/update targeting area1 (-3) while keeping existing saved address readable with service_area_active = false.
    ASSERT geography.update_service_area(op, area1, 1, 'كريتر', false) = 2;
    ASSERT (SELECT service_area_active FROM geography.customer_saved_addresses WHERE provider_subject = cust1 AND id = a1) = false;
    ASSERT geography.create_customer_address(cust1, 'جديد', area1, 'شارع 1', 'علي', false) = -3;
    ASSERT geography.update_customer_address(cust1, a1, rev1, 'المنزل', area1, 'شارع 2', 'علي', true) = -3;

    -- Max 20 addresses per person: create 19 more on area2 (total 20), 21st returns -5.
    FOR i IN 2..20 LOOP
        extra_id := geography.create_customer_address(cust1, 'عنوان ' || i, area2, 'شارع ' || i, 'علي', false);
        ASSERT extra_id > 0;
    END LOOP;
    ASSERT geography.create_customer_address(cust1, 'فائض', area2, 'شارع 21', 'علي', false) = -5;
END $$;

ROLLBACK;
