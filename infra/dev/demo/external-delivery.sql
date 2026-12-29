-- Prepare an idempotent synthetic external delivery quote for Merchant (person_id=1, مخبز التجربة).
-- Replays preserve existing state. STRICT INVARIANT: No external goods value is stored.
DO $$
DECLARE
    merchant uuid;
    shop bigint;
    existing_store bigint;
    req_id uuid := '00000000-0000-4000-8000-00000000c201';
    quoted jsonb;
BEGIN
    SELECT provider_subject INTO STRICT merchant
    FROM identity.identity_links
    WHERE person_id = 1;

    SELECT store_id INTO STRICT shop
    FROM merchants.store_drafts
    WHERE original_name = 'مخبز التجربة';

    SELECT store_id INTO existing_store
    FROM fulfillment.external_delivery_requests
    WHERE request_id = req_id;
    IF FOUND THEN
        IF existing_store <> shop THEN
            RAISE EXCEPTION 'Conflicting external delivery demo scenario';
        END IF;
        RETURN;
    END IF;

    quoted := fulfillment.quote_external_delivery(
        merchant,
        req_id,
        shop,
        'مخبز التجربة',
        'صنعاء',
        'شارع الزبيري - جولة عصر',
        'سالم عبدالله',
        '770123456',
        'حي حدة - قرب المركز التجاري',
        15.322,
        44.191,
        2500,
        'YER'
    );
    IF quoted->>'state' IS DISTINCT FROM 'quoted' THEN
        RAISE EXCEPTION 'Synthetic external delivery quote failed: %', quoted;
    END IF;
END;
$$;
