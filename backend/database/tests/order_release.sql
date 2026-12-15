-- Run with psql on a fresh, disposable migrated database as migration owner.
\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts = on;
INSERT INTO identity.people VALUES (1),(2),(3);
INSERT INTO identity.identity_links
SELECT lpad(id::text,32,'0')::uuid, id FROM identity.people WHERE id IN (1,2,3);
INSERT INTO operators.operators VALUES (1,3,'active');
INSERT INTO merchants.merchants VALUES (1,2,'active');
INSERT INTO merchants.stores VALUES (1,'Store');
INSERT INTO merchants.store_owners VALUES (1,1);
INSERT INTO identity.store_access_grants VALUES (2,1,NULL);
INSERT INTO merchants.store_drafts
    (store_id, request_id, original_name, city, address, activity, stage, published_at)
VALUES (1,gen_random_uuid(),'Store','City','Street','Food','published',now());
INSERT INTO catalog.store_items
    (id,store_id,request_id,title,unit,price_minor,currency,stock_qty)
VALUES (1,1,gen_random_uuid(),'Bread','piece',100,'YER',10);

SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
    customer uuid := lpad('1',32,'0');
    merchant uuid := lpad('2',32,'0');
    operator_id uuid := lpad('3',32,'0');
    oid bigint;
    receipt bigint;
BEGIN
    ASSERT NOT has_function_privilege('commerce.cancel_and_restock(uuid,bigint,bigint)','EXECUTE');
    ASSERT NOT has_function_privilege('commerce.apply_store_transition(uuid,bigint,bigint,bigint,text)','EXECUTE');
    ASSERT NOT has_function_privilege('finance.release_if_held(uuid,bigint)','EXECUTE');
    ASSERT finance.credit_customer_wallet(operator_id,1,gen_random_uuid(),1000,'YER') > 0;
    oid := commerce.create_order(customer,1,gen_random_uuid(),ARRAY[1]::bigint[],ARRAY[2]);
    ASSERT oid > 0;
    ASSERT catalog.update_item(merchant,1,1,1,'Bread','piece',100,'YER',10,true) = -1;
    ASSERT finance.hold_order_payment(customer,oid,gen_random_uuid()) > 0;
    ASSERT commerce.cancel_customer_order(merchant,oid,1) = 0;
    ASSERT commerce.transition_store_order(customer,1,oid,1,'reject') = 0;
    ASSERT commerce.cancel_customer_order(customer,oid,2) = -1;
    ASSERT (SELECT balance_minor FROM finance.customer_wallets) = 800;
    ASSERT commerce.cancel_customer_order(customer,oid,1) = 2;
    ASSERT (SELECT balance_minor FROM finance.customer_wallets) = 1000;
    ASSERT commerce.cancel_customer_order(customer,oid,1) = 2;
    receipt := finance.release_order_hold(customer,oid);
    ASSERT receipt > 0 AND finance.release_order_hold(customer,oid) = receipt;
    ASSERT (SELECT stock_qty = 10 AND revision = 3 FROM catalog.owner_items);

    oid := commerce.create_order(customer,1,gen_random_uuid(),ARRAY[1]::bigint[],ARRAY[3]);
    ASSERT finance.hold_order_payment(customer,oid,gen_random_uuid()) > 0;
    ASSERT commerce.transition_store_order(merchant,1,oid,1,'reject') = 2;
    ASSERT commerce.transition_store_order(merchant,1,oid,1,'reject') = 2;
    ASSERT (SELECT balance_minor FROM finance.customer_wallets) = 1000;

    oid := commerce.create_order(customer,1,gen_random_uuid(),ARRAY[1]::bigint[],ARRAY[1]);
    ASSERT commerce.cancel_customer_order(customer,oid,1) = 2;
    ASSERT finance.hold_order_payment(customer,oid,gen_random_uuid()) = -1;
    ASSERT (SELECT stock_qty = 10 AND revision = 7 FROM catalog.owner_items);
    ASSERT catalog.update_item(merchant,1,1,7,'Bread','piece',100,'YER',11,true) = 8;
    ASSERT (SELECT revision FROM catalog.owner_items) = 8;
END;
$$;
RESET ROLE;

-- Force a real posting failure after restocking. Neither change may survive.
ALTER TABLE finance.journal_entries ADD CONSTRAINT simulate_failure
    CHECK (reference_type <> 'order_release') NOT VALID;
SET LOCAL ROLE scope_runtime;
DO $$
DECLARE
    customer uuid := lpad('1',32,'0');
    oid bigint;
BEGIN
    oid := commerce.create_order(customer,1,gen_random_uuid(),ARRAY[1]::bigint[],ARRAY[2]);
    ASSERT finance.hold_order_payment(customer,oid,gen_random_uuid()) > 0;
    BEGIN
        PERFORM commerce.cancel_customer_order(customer,oid,1);
        RAISE EXCEPTION 'Expected a failed release';
    EXCEPTION WHEN check_violation THEN
        ASSERT SQLERRM LIKE '%simulate_failure%';
    END;
    ASSERT (SELECT status = 'pending' AND revision = 1 FROM commerce.customer_orders WHERE id = oid);
    ASSERT (SELECT stock_qty = 9 AND revision = 9 FROM catalog.owner_items);
    ASSERT (SELECT balance_minor FROM finance.customer_wallets) = 800;
END;
$$;
RESET ROLE;
DO $$
BEGIN
    ASSERT (SELECT count(*) FROM finance.journal_entries WHERE reference_type = 'order_release') = 2;
    ASSERT (SELECT balance_minor FROM finance.accounts WHERE account_kind = 'escrow') = 200;
    ASSERT NOT EXISTS (SELECT FROM finance.postings GROUP BY entry_id HAVING sum(amount_minor) <> 0);
END;
$$;
ROLLBACK;
