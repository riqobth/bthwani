-- Explicit opt-in only on the synthetic Compose database. On conflict with
-- other fixtures abort the transaction rather than attaching to their people.
DO $$
DECLARE
    buyer uuid := '@customer';
    courier uuid := '@captain';
    reviewer uuid := gen_random_uuid();
    merchant uuid;
    shop bigint;
    item bigint;
    purchase bigint;
    city_id bigint;
    area_id bigint;
    wallet_ref uuid := gen_random_uuid();
    transfer_ref uuid := gen_random_uuid();
    receipt jsonb;
BEGIN
    IF NOT EXISTS (SELECT FROM identity.identity_links WHERE provider_subject=buyer AND person_id=7101)
       OR NOT EXISTS (SELECT FROM identity.identity_links WHERE provider_subject=courier AND person_id=7102)
    THEN RAISE EXCEPTION 'Demo participants are not provisioned'; END IF;
    IF EXISTS (SELECT FROM identity.people WHERE id=7103) THEN
        IF NOT EXISTS (SELECT FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
                       WHERE l.person_id=7103) THEN
            RAISE EXCEPTION 'Conflicting demo reviewer';
        END IF;
        RETURN;
    END IF;
    SELECT provider_subject INTO STRICT merchant FROM identity.identity_links WHERE person_id=1;
    INSERT INTO identity.people VALUES (7103);
    INSERT INTO identity.identity_links VALUES (reviewer,7103);
    INSERT INTO operators.operators VALUES (7103,7103,'active');
    shop := merchants.create_draft(merchant,gen_random_uuid(),'مخبز التجربة');
    IF shop <= 0 OR merchants.save_draft(merchant,shop,1,'مخبز التجربة','مدينة تجريبية','شارع تجريبي','مخبز','submitted') <> 2 THEN
        RAISE EXCEPTION 'Demo Store creation failed';
    END IF;
    IF merchants.review_submission(reviewer,shop,2,'publish','') <> 3 THEN
        RAISE EXCEPTION 'Demo Store publication failed';
    END IF;
    INSERT INTO fulfillment.memberships VALUES (7102,shop,true);
    item := catalog.create_item(merchant,shop,gen_random_uuid(),'خبز بر','رغيف',300,'YER',10,true);
    city_id := geography.create_city(reviewer,'YE','مدينة تجربة التوصيل');
    area_id := geography.create_service_area(reviewer,city_id,'منطقة تجربة التوصيل');
    IF city_id <= 0 OR area_id <= 0 OR
       merchants.set_store_availability(merchant,shop,1,true,'',true,true,next_service_area_ids=>ARRAY[area_id]) <> 2 THEN
        RAISE EXCEPTION 'Demo destination approval failed';
    END IF;
    purchase := commerce.create_order(buyer,shop,gen_random_uuid(),ARRAY[item],ARRAY[2],
        'delivery',area_id,'شارع التوصيل التجريبي','مستلم تجريبي');
    INSERT INTO finance.synthetic_customer_wallet_bindings(provider,wallet_ref,person_id)
    VALUES ('synthetic-a',wallet_ref,7101);
    receipt := finance.reconcile_synthetic_topup(reviewer,'synthetic-a',transfer_ref,wallet_ref,
        'confirmed','YER',600,0,600);
    IF purchase <= 0 OR receipt->>'status' <> 'confirmed' THEN
        RAISE EXCEPTION 'Demo order creation failed';
    END IF;
    UPDATE operators.operators SET state='suspended' WHERE person_id=7103;
    IF finance.hold_order_payment(buyer,purchase,gen_random_uuid()) <= 0 THEN
        RAISE EXCEPTION 'Demo hold failed';
    END IF;
    IF commerce.transition_store_order(merchant,shop,purchase,1,'accept') <> 2 THEN
        RAISE EXCEPTION 'Demo acceptance failed';
    END IF;
    IF commerce.transition_store_order(merchant,shop,purchase,2,'mark_ready') <> 3 THEN
        RAISE EXCEPTION 'Demo preparation failed';
    END IF;
END;
$$;
