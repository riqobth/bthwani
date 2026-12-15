\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
    customer uuid := lpad('8101',32,'0');
    merchant uuid := lpad('8102',32,'0');
    operator_id uuid := lpad('8103',32,'0');
    oid bigint;
BEGIN
    ASSERT finance.credit_customer_wallet(operator_id,8101,gen_random_uuid(),1000,'YER') > 0;
    oid := commerce.create_order(customer,8101,'81010000-0000-4000-8000-000000000002',ARRAY[8101]::bigint[],ARRAY[1]);
    ASSERT oid > 0;
    ASSERT finance.hold_order_payment(customer,oid,gen_random_uuid()) > 0;
    ASSERT commerce.transition_store_order(merchant,8101,oid,1,'accept') = 2;
    ASSERT commerce.transition_store_order(merchant,8101,oid,2,'mark_ready') = 3;
    ASSERT commerce.transition_store_order(merchant,8101,oid,3,'complete') = 4;
    ASSERT commerce.create_order(customer,8101,'81010000-0000-4000-8000-000000000003',ARRAY[8101]::bigint[],ARRAY[1]) > 0;
    oid := commerce.create_order(customer,8101,'81010000-0000-4000-8000-000000000004',ARRAY[8101]::bigint[],ARRAY[1]);
    ASSERT oid > 0;
    ASSERT finance.hold_order_payment(customer,oid,gen_random_uuid()) > 0;
    ASSERT commerce.transition_store_order(merchant,8101,oid,1,'accept') = 2;
    ASSERT commerce.transition_store_order(merchant,8101,oid,2,'mark_ready') = 3;
    ASSERT commerce.transition_store_order(merchant,8101,oid,3,'complete') = 4;
    ASSERT finance.settle_completed_order(merchant,8101,oid,500) > 0;
END;
$$;
COMMIT;
