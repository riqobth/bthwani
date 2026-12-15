\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
INSERT INTO identity.people VALUES (8101),(8102),(8103);
INSERT INTO identity.identity_links
SELECT lpad(id::text,32,'0')::uuid, id FROM identity.people WHERE id IN (8101,8102,8103);
INSERT INTO operators.operators VALUES (8103,8103,'active');
INSERT INTO merchants.merchants VALUES (8102,8102,'active');
INSERT INTO merchants.stores VALUES (8101,'Synthetic legacy settlement');
INSERT INTO merchants.store_owners VALUES (8101,8102);
INSERT INTO identity.store_access_grants VALUES (8102,8101,NULL);
INSERT INTO merchants.store_drafts
(store_id, request_id, original_name, city, address, activity, stage, published_at)
VALUES (8101,gen_random_uuid(),'Synthetic legacy settlement','City','Street','Food','published',now());
INSERT INTO catalog.store_items
(id,store_id,request_id,title,unit,price_minor,currency,stock_qty)
VALUES (8101,8101,gen_random_uuid(),'Fixture','piece',450,'YER',10);
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
    customer uuid := lpad('8101',32,'0');
    merchant uuid := lpad('8102',32,'0');
    operator_id uuid := lpad('8103',32,'0');
    oid bigint;
BEGIN
    ASSERT finance.credit_customer_wallet(operator_id,8101,gen_random_uuid(),1000,'YER') > 0;
    oid := commerce.create_order(customer,8101,'81010000-0000-4000-8000-000000000001',ARRAY[8101]::bigint[],ARRAY[1]);
    ASSERT oid > 0;
    ASSERT finance.hold_order_payment(customer,oid,gen_random_uuid()) > 0;
    ASSERT commerce.transition_store_order(merchant,8101,oid,1,'accept') = 2;
    ASSERT commerce.transition_store_order(merchant,8101,oid,2,'mark_ready') = 3;
    ASSERT commerce.transition_store_order(merchant,8101,oid,3,'complete') = 4;
    ASSERT finance.settle_completed_order(merchant,8101,oid,500) > 0;
END;
$$;
COMMIT;
