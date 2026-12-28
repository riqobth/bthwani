-- Run after the synthetic checkout store is installed in the disposable database.
BEGIN;
INSERT INTO identity.people(id) VALUES (905001);
INSERT INTO identity.identity_links(provider_subject,person_id)
VALUES ('00000000-0000-4000-8000-000000902002',902002),
       ('00000000-0000-4000-8000-000000905001',905001);
INSERT INTO identity.store_access_grants(person_id,store_id) VALUES (902002,902002);
INSERT INTO operators.operators(id,person_id,state) VALUES (905001,905001,'active');

DO $test$
DECLARE
    merchant uuid := '00000000-0000-4000-8000-000000902002';
    operator_subject uuid := '00000000-0000-4000-8000-000000905001';
    request_key uuid := '00000000-0000-4000-8000-000000905002';
    category jsonb;
    product jsonb;
    receipt jsonb;
    item bigint;
    revision bigint;
    title text;
BEGIN
    category := catalog.manage_product_category(operator_subject,'create',0,
        '00000000-0000-4000-8000-000000905003',NULL,
        '{"nameAr":"تصنيف عرض تجريبي","nameEn":"Synthetic offer category","aliases":[],"active":true,"parentId":null,"sortOrder":10,"icon":"grid"}');
    IF jsonb_typeof(category) IS DISTINCT FROM 'object' THEN
        RAISE EXCEPTION 'Category creation failed: %',category;
    END IF;
    product := catalog.create_categorized_shared_product(operator_subject,
        '00000000-0000-4000-8000-000000905004',(category->>'id')::bigint,
        'Synthetic offer product','','Unit','{}','');
    IF jsonb_typeof(product) IS DISTINCT FROM 'object' THEN
        RAISE EXCEPTION 'Product creation failed: %',product;
    END IF;
    receipt := catalog.create_shared_catalogue_offer(merchant,902002,
        (product->>'variantId')::bigint,request_key,'unit',100,'USD',10,true);
    IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN
        RAISE EXCEPTION 'Offer creation failed: %',receipt;
    END IF;
    item := (receipt->>'itemId')::bigint;
    SELECT i.revision,p.title INTO STRICT revision,title
    FROM catalog.store_items i
    JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
    JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
    JOIN catalog.effective_products p ON p.id=v.product_id AND p.store_id=v.store_id
    WHERE i.id=item;
    IF catalog.update_item(merchant,902002,item,revision,title,'unit',150,'USD',3,false)<=revision THEN
        RAISE EXCEPTION 'Offer update failed';
    END IF;
    IF catalog.create_shared_catalogue_offer(merchant,902002,(product->>'variantId')::bigint,
        request_key,'unit',100,'USD',10,true) IS DISTINCT FROM receipt THEN
        RAISE EXCEPTION 'Original creation receipt changed after offer update';
    END IF;
    IF catalog.create_shared_catalogue_offer(merchant,902002,(product->>'variantId')::bigint,
        request_key,'unit',150,'USD',3,false) IS DISTINCT FROM '409'::jsonb THEN
        RAISE EXCEPTION 'Mutable offer values were accepted as the original request';
    END IF;
    IF catalog.create_shared_catalogue_offer(merchant,902002,(product->>'variantId')::bigint,
        '00000000-0000-4000-8000-000000902007','unit',100,'USD',10,true) IS DISTINCT FROM '409'::jsonb THEN
        RAISE EXCEPTION 'An offer without an original creation intent was replayed';
    END IF;
    IF catalog.create_shared_catalogue_offer('00000000-0000-4000-8000-000000905099',902002,
        (product->>'variantId')::bigint,request_key,'unit',100,'USD',10,true) IS NOT NULL THEN
        RAISE EXCEPTION 'Another subject recovered the offer receipt';
    END IF;
END;
$test$;
ROLLBACK;
