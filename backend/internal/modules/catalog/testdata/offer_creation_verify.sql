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
    opening bigint;
    proposal jsonb;
    private_variant bigint;
    private_product bigint;
    private_offer jsonb;
    image_one bytea := decode('ffd8ff'||repeat('00',13),'hex');
    image_two bytea := decode('ffd8ff'||repeat('01',13),'hex');
    image_digest text := encode(sha256(image_one),'hex');
BEGIN
    category := catalog.manage_product_category(operator_subject,'create',0,
        '00000000-0000-4000-8000-000000905003',NULL,
        '{"nameAr":"تصنيف عرض تجريبي","nameEn":"Synthetic offer category","aliases":[],"active":true,"parentId":null,"sortOrder":10,"icon":"grid"}');
    IF jsonb_typeof(category) IS DISTINCT FROM 'object' THEN
        RAISE EXCEPTION 'Category creation failed: %',category;
    END IF;
    product := catalog.create_categorized_public_product(operator_subject,
        '00000000-0000-4000-8000-000000905004',(category->>'id')::bigint,
        'Synthetic offer product','','Unit','{}','');
    IF jsonb_typeof(product) IS DISTINCT FROM 'object' THEN
        RAISE EXCEPTION 'Product creation failed: %',product;
    END IF;
    IF catalog.set_operator_variant_image(operator_subject,(product->>'variantId')::bigint,'',image_one)<>200 THEN
      RAISE EXCEPTION 'Public image write failed'; END IF;
    IF catalog.set_operator_variant_image(operator_subject,(product->>'variantId')::bigint,'',image_one)<>200 THEN
      RAISE EXCEPTION 'Public image replay failed'; END IF;
    IF catalog.set_operator_variant_image(operator_subject,(product->>'variantId')::bigint,'',image_two)<>409 THEN
      RAISE EXCEPTION 'Public image conflict failed'; END IF;
    IF catalog.set_operator_variant_image(operator_subject,(product->>'variantId')::bigint,image_digest,'bad'::bytea)<>400 THEN
      RAISE EXCEPTION 'Public image validation failed'; END IF;
    receipt := catalog.create_catalogue_offer(merchant,902002,
        (product->>'variantId')::bigint,request_key,'unit',100,'USD',10,true);
    IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN
        RAISE EXCEPTION 'Offer creation failed: %',receipt;
    END IF;
    item := (receipt->>'itemId')::bigint;
    SELECT i.revision,p.title INTO STRICT revision,title
    FROM catalog.store_items i
    JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
    JOIN catalog.variant_details p ON p.id=k.variant_id
    WHERE i.id=item;
    IF catalog.update_item(merchant,902002,item,revision,150,'USD',false)<=revision THEN
        RAISE EXCEPTION 'Offer update failed';
    END IF;
    SELECT s.available_qty INTO STRICT opening FROM catalog.store_items i
    JOIN inventory.stock s ON s.id=i.stock_id WHERE i.id=item;
    IF opening<>10 THEN RAISE EXCEPTION 'Offer editing changed physical stock: %',opening; END IF;
    IF catalog.create_catalogue_offer(merchant,902002,(product->>'variantId')::bigint,
        request_key,'unit',100,'USD',10,true) IS DISTINCT FROM receipt THEN
        RAISE EXCEPTION 'Original creation receipt changed after offer update';
    END IF;
    IF catalog.create_catalogue_offer(merchant,902002,(product->>'variantId')::bigint,
        request_key,'unit',150,'USD',3,false) IS DISTINCT FROM '409'::jsonb THEN
        RAISE EXCEPTION 'Mutable offer values were accepted as the original request';
    END IF;
    IF catalog.create_catalogue_offer(merchant,902002,(product->>'variantId')::bigint,
        '00000000-0000-4000-8000-000000902007','unit',100,'USD',10,true) IS DISTINCT FROM '409'::jsonb THEN
        RAISE EXCEPTION 'An offer without an original creation intent was replayed';
    END IF;
    IF catalog.create_catalogue_offer('00000000-0000-4000-8000-000000905099',902002,
        (product->>'variantId')::bigint,request_key,'unit',100,'USD',10,true) IS NOT NULL THEN
        RAISE EXCEPTION 'Another subject recovered the offer receipt';
    END IF;
    proposal:=catalog.submit_categorized_proposal(merchant,902002,
        '00000000-0000-4000-8000-000000905020','store','Synthetic private cake','','Whole','{}','',
        (category->>'id')::bigint);
    IF jsonb_typeof(proposal) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Private proposal failed: %',proposal; END IF;
    proposal:=catalog.resolve_proposal(operator_subject,(proposal->>'id')::bigint,'create',0,'');
    IF jsonb_typeof(proposal) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Private identity failed: %',proposal; END IF;
    private_variant:=(proposal->'variant'->>'variantId')::bigint;
    private_product:=(proposal->'variant'->>'productId')::bigint;
    IF catalog.operator_variant_image(operator_subject,private_variant) IS DISTINCT FROM '404'::jsonb OR
       catalog.update_public_product(operator_subject,private_product,1,'Changed','') IS DISTINCT FROM '404'::jsonb OR
       catalog.update_variant(operator_subject,private_variant,1,'Changed','{}','') IS DISTINCT FROM '404'::jsonb
    THEN RAISE EXCEPTION 'Private identity was exposed through a public management operation'; END IF;
    IF catalog.set_operator_variant_image(operator_subject,private_variant,'',image_one)<>404 THEN
      RAISE EXCEPTION 'Operator could write a private image'; END IF;
    IF catalog.set_private_variant_image(merchant,902002,private_variant,'',image_one,'Synthetic rights',false)<>400 THEN
      RAISE EXCEPTION 'Private image without rights was accepted'; END IF;
    IF catalog.set_private_variant_image(merchant,902002,private_variant,'',image_one,'Synthetic rights',true)<>200 THEN
      RAISE EXCEPTION 'Private image write failed'; END IF;
    IF catalog.set_private_variant_image(merchant,902002,private_variant,'',image_one,'Synthetic rights',true)<>200 THEN
      RAISE EXCEPTION 'Private image replay failed'; END IF;
    IF catalog.set_private_variant_image(merchant,902002,private_variant,'',image_two,'Synthetic rights',true)<>409 THEN
      RAISE EXCEPTION 'Private image conflict failed'; END IF;
    IF (SELECT count(*) FROM catalog.catalogue_events WHERE product_id=private_product AND action='private_variant_image')<>1 THEN
      RAISE EXCEPTION 'Private image replay duplicated the audit event'; END IF;
    BEGIN
      INSERT INTO catalog.store_skus(variant_id,store_id) VALUES(private_variant,902099);
      RAISE EXCEPTION 'Private variant was attached to another Store';
    EXCEPTION WHEN check_violation THEN NULL; END;
    private_offer:=catalog.create_catalogue_offer(merchant,902002,private_variant,
      '00000000-0000-4000-8000-000000905021','unit',200,'USD',4,true);
    IF jsonb_typeof(private_offer) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Private offer failed: %',private_offer; END IF;
    IF catalog.create_catalogue_offer(merchant,902002,private_variant,
      '00000000-0000-4000-8000-000000905022','unit',300,'USD',4,true) IS DISTINCT FROM '409'::jsonb
    THEN RAISE EXCEPTION 'Duplicate offer was allowed'; END IF;
    proposal:=catalog.request_promotion(merchant,902002,'00000000-0000-4000-8000-000000905023',private_variant,true);
    IF jsonb_typeof(proposal) IS DISTINCT FROM 'object' OR
      jsonb_typeof(catalog.operator_variant_image(operator_subject,private_variant)) IS DISTINCT FROM 'object'
    THEN RAISE EXCEPTION 'Consented publication review failed: %',proposal; END IF;
    proposal:=catalog.resolve_proposal(operator_subject,(proposal->>'id')::bigint,'create',0,'');
    IF catalog.set_private_variant_image(merchant,902002,private_variant,image_digest,image_two,'Synthetic rights',true)<>404 OR
       catalog.operator_variant_image(operator_subject,private_variant)->>'digest' IS DISTINCT FROM image_digest
    THEN RAISE EXCEPTION 'Publication did not preserve image ownership and content'; END IF;
    IF (proposal->'variant'->>'variantId')::bigint IS DISTINCT FROM private_variant OR
       (SELECT scope_store_id FROM catalog.products WHERE id=private_product) IS NOT NULL OR
       NOT EXISTS(SELECT FROM catalog.store_items i JOIN catalog.store_skus k ON k.id=i.sku_id
          WHERE i.id=(private_offer->>'itemId')::bigint AND k.variant_id=private_variant)
    THEN RAISE EXCEPTION 'Publication changed identity or offer: %',proposal; END IF;
END;
$test$;
ROLLBACK;
