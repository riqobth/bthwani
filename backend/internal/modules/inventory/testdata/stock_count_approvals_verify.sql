-- Run after the synthetic checkout store is installed in the disposable database.
BEGIN;
INSERT INTO identity.people(id) VALUES (906001);
INSERT INTO identity.identity_links(provider_subject,person_id)
VALUES ('00000000-0000-4000-8000-000000902002',902002),
       ('00000000-0000-4000-8000-000000906001',906001);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (902002,902002);
INSERT INTO operators.operators(id,person_id,state) VALUES (906001,906001,'active');

DO $test$
DECLARE
    merchant uuid := '00000000-0000-4000-8000-000000902002';
    operator_subject uuid := '00000000-0000-4000-8000-000000906001';
    request_key uuid := '00000000-0000-4000-8000-000000906005';
    category jsonb;
    product jsonb;
    offer jsonb;
    receipt jsonb;
    item bigint;
    stock uuid;
    basis bigint;
BEGIN
    category := catalog.manage_product_category(operator_subject,'create',0,
        '00000000-0000-4000-8000-000000906002',NULL,
        '{"nameAr":"تصنيف جرد تجريبي","nameEn":"Synthetic count category","aliases":[],"active":true,"parentId":null,"sortOrder":10,"icon":"grid"}');
    IF jsonb_typeof(category) IS DISTINCT FROM 'object' THEN
        RAISE EXCEPTION 'Category creation failed: %',category;
    END IF;
    product := catalog.create_categorized_public_product(operator_subject,
        '00000000-0000-4000-8000-000000906003',(category->>'id')::bigint,
        'Synthetic measured product','','Unit','{}','');
    IF jsonb_typeof(product) IS DISTINCT FROM 'object' THEN
        RAISE EXCEPTION 'Product creation failed: %',product;
    END IF;
    offer := catalog.create_variable_sale_offer(merchant,902002,(product->>'variantId')::bigint,
        '00000000-0000-4000-8000-000000906004','mass',200,'USD',10000,true);
    IF jsonb_typeof(offer) IS DISTINCT FROM 'object' THEN
        RAISE EXCEPTION 'Measured offer creation failed: %',offer;
    END IF;
    item := (offer->>'itemId')::bigint;
    SELECT stock_id INTO STRICT stock FROM catalog.store_items WHERE id=item;
    SELECT max(id) INTO STRICT basis FROM inventory.movements WHERE stock_id=stock;
    IF inventory.approve_stock_count(merchant,902002,item,request_key,stock,NULL,NULL,false,
        basis,9000,'Synthetic count') IS DISTINCT FROM '404'::jsonb THEN
        RAISE EXCEPTION 'A measured count entered the ordinary count path';
    END IF;
    receipt := inventory.approve_measured_stock_count(merchant,902002,item,'mass',request_key,
        stock,NULL,NULL,false,basis,9000,'Synthetic count');
    IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' OR receipt->>'reason' IS DISTINCT FROM 'Synthetic count'
       OR receipt->>'approvedBy' IS DISTINCT FROM '902002' THEN
        RAISE EXCEPTION 'Measured count approval failed: %',receipt;
    END IF;
    IF inventory.approve_measured_stock_count(merchant,902002,item,'mass',request_key,
        stock,NULL,NULL,false,basis,9000,'Synthetic count') IS DISTINCT FROM receipt THEN
        RAISE EXCEPTION 'Measured count replay changed the receipt';
    END IF;
    IF inventory.approve_measured_stock_count(merchant,902002,item,'mass',request_key,
        stock,NULL,NULL,false,basis,9000,NULL) IS DISTINCT FROM '400'::jsonb THEN
        RAISE EXCEPTION 'A count without a reason was accepted';
    END IF;
    IF inventory.approve_measured_stock_count(merchant,902002,item,'mass',request_key,
        stock,NULL,NULL,false,basis,9000,'Another reason') IS DISTINCT FROM '409'::jsonb THEN
        RAISE EXCEPTION 'A conflicting count replay was accepted';
    END IF;
    IF inventory.approve_measured_stock_count('00000000-0000-4000-8000-000000906099',
        902002,item,'mass',request_key,stock,NULL,NULL,false,basis,9000,'Synthetic count') IS DISTINCT FROM '404'::jsonb THEN
        RAISE EXCEPTION 'Another subject recovered a count';
    END IF;
    IF (SELECT count(*) FROM inventory.count_approvals WHERE request_id=request_key)<>1 THEN
        RAISE EXCEPTION 'Count approval was not recorded exactly once';
    END IF;
END;
$test$;
ROLLBACK;
