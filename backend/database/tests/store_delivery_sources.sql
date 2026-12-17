\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
INSERT INTO identity.people(id) VALUES (8981),(8982),(8983);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('89810000-0000-4000-8000-000000000001',8981),
 ('89820000-0000-4000-8000-000000000001',8982),
 ('89830000-0000-4000-8000-000000000001',8983);
INSERT INTO operators.operators(id,person_id,state) VALUES (8981,8981,'active');
INSERT INTO merchants.merchants(id,person_id,state) VALUES (8982,8982,'active');
DO $$
BEGIN
    ASSERT NOT has_table_privilege('scope_runtime', 'merchants.store_availability', 'UPDATE');
END $$;
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
    op uuid := '89810000-0000-4000-8000-000000000001';
    merch uuid := '89820000-0000-4000-8000-000000000001';
    cust uuid := '89830000-0000-4000-8000-000000000001';
    city_id bigint;
    area_id bigint;
    target_store bigint;
    item_id bigint;
    rev bigint;
    order_store bigint;
    order_bthwani bigint;
    stock_before integer;
BEGIN
    city_id := geography.create_city(op, 'YE', 'Aden');
    area_id := geography.create_service_area(op, city_id, 'Crater');
    target_store := merchants.create_draft(merch, '89820000-0000-4000-8000-000000000002', 'Al Noor');
    ASSERT merchants.save_draft(merch, target_store, 1, 'Al Noor', 'Aden', 'Main St', 'Grocery', 'submitted') = 2;
    ASSERT merchants.review_submission(op, target_store, 2, 'publish', 'ok') = 3;

    rev := merchants.set_store_availability(merch, target_store, 1, true, '', true, true, NULL, NULL, NULL, ARRAY[area_id]::bigint[], true, true);
    ASSERT rev = 2;

    -- Disabling both delivery sources while delivery is enabled must fail (-3).
    ASSERT merchants.set_store_availability(merch, target_store, rev, true, '', true, true, NULL, NULL, NULL, NULL, false, false) = -3;

    item_id := catalog.create_item(merch, target_store, '89820000-0000-4000-8000-000000000003', 'Coffee', 'kg', 500, 'YER', 5, true);
    ASSERT item_id > 0;

    -- Commit a 'store' delivery order while both sources are enabled.
    order_store := commerce.create_order_with_delivery_source(
        cust, target_store, '89830000-0000-4000-8000-000000000001',
        ARRAY[item_id], ARRAY[1], 'delivery', area_id, 'Crater 1', 'Ali', 'store'
    );
    ASSERT order_store > 0;

    -- Disable store delivery, keep platform delivery enabled.
    rev := merchants.set_store_availability(merch, target_store, rev, true, '', true, true, NULL, NULL, NULL, NULL, false, true);
    ASSERT rev = 3;

    SELECT stock_qty INTO stock_before FROM catalog.owner_items WHERE provider_subject = merch AND store_id = target_store AND id = item_id;

    -- New 'store' delivery order must be rejected (-1) with zero stock mutation.
    ASSERT commerce.create_order_with_delivery_source(
        cust, target_store, '89830000-0000-4000-8000-000000000002',
        ARRAY[item_id], ARRAY[1], 'delivery', area_id, 'Crater 2', 'Ali', 'store'
    ) = -1;
    ASSERT (SELECT stock_qty FROM catalog.owner_items WHERE provider_subject = merch AND store_id = target_store AND id = item_id) = stock_before;

    -- Idempotent retry of already-committed 'store' order must still succeed.
    ASSERT commerce.create_order_with_delivery_source(
        cust, target_store, '89830000-0000-4000-8000-000000000001',
        ARRAY[item_id], ARRAY[1], 'delivery', area_id, 'Crater 1', 'Ali', 'store'
    ) = order_store;

    -- New 'bthwani' delivery order succeeds.
    order_bthwani := commerce.create_order_with_delivery_source(
        cust, target_store, '89830000-0000-4000-8000-000000000003',
        ARRAY[item_id], ARRAY[1], 'delivery', area_id, 'Crater 3', 'Ali', 'bthwani'
    );
    ASSERT order_bthwani > 0;
END $$;

ROLLBACK;
