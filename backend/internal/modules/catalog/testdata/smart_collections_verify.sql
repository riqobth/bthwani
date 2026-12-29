-- Isolated verification fixture for Decision #287: dynamic storefront smart collections.
BEGIN;
DO $$
DECLARE
    res jsonb;
    target_store bigint;
    item_id bigint;
    coupon_id bigint;
    campaign_id bigint;
BEGIN
    -- Invalid inputs return 400.
    IF catalog.public_smart_collection(1, 'unknown', 10) <> '400'::jsonb THEN
        RAISE EXCEPTION 'Expected 400 for invalid collection key';
    END IF;
    IF catalog.public_smart_collection(1, 'newest', 0) <> '400'::jsonb THEN
        RAISE EXCEPTION 'Expected 400 for zero limit';
    END IF;
    IF catalog.public_smart_collection(1, 'newest', 25) <> '400'::jsonb THEN
        RAISE EXCEPTION 'Expected 400 for limit > 24';
    END IF;

    -- Missing store returns 404.
    IF catalog.public_smart_collection(999999999, 'newest', 12) <> '404'::jsonb THEN
        RAISE EXCEPTION 'Expected 404 for unpublished/missing store';
    END IF;

    -- Pick an existing published store with at least one in-stock public offer in refund_check.
    SELECT i.store_id, i.id INTO target_store, item_id
      FROM catalog.public_store_items i
     WHERE i.stock_qty > 0
     ORDER BY i.id DESC
     LIMIT 1;

    IF target_store IS NULL THEN
        RAISE EXCEPTION 'Expected at least one eligible store item in refund_check';
    END IF;

    -- Newest collection returns the eligible item with Arabic title and null discount.
    res := catalog.public_smart_collection(target_store, 'newest', 12);
    IF res->>'collectionKey' <> 'newest' OR res->>'titleAr' <> 'الأحدث' OR jsonb_array_length(res->'items') < 1 THEN
        RAISE EXCEPTION 'Unexpected newest smart collection result: %', res;
    END IF;
    IF NOT EXISTS(SELECT FROM jsonb_array_elements(res->'items') e WHERE e->'entry'->>'kind'='fixed')
       OR EXISTS(SELECT FROM jsonb_array_elements(res->'items') e
         WHERE e->'entry'->>'kind'='fixed' AND NOT EXISTS(
          SELECT FROM catalog.public_store_items i WHERE i.store_id=target_store
           AND i.id=(e->'entry'->'offer'->>'id')::bigint AND i.offer=e->'entry'->'offer')) THEN
      RAISE EXCEPTION 'Fixed collection projection differs from catalogue: %',res;
    END IF;
    IF (res->'items'->0->'discount') <> 'null'::jsonb THEN
        RAISE EXCEPTION 'Expected null discount for newest collection';
    END IF;

    -- Create an active percent_bps campaign for the store and verify 'discounted' collection picks it up.
    INSERT INTO promotions.coupons (store_id, code, title, discount_type, discount_value, min_subtotal_minor, active)
    VALUES (target_store, 'SMART10', 'خصم ذكي 10%', 'percent_bps', 1000, 0, true)
    RETURNING id INTO coupon_id;

    INSERT INTO promotions.campaigns (store_id, coupon_id, title, starts_at, ends_at, enabled)
    VALUES (target_store, coupon_id, 'حملة المجموعات الذكية', statement_timestamp() - interval '1 hour', statement_timestamp() + interval '1 day', true)
    RETURNING id INTO campaign_id;

    res := catalog.public_smart_collection(target_store, 'discounted', 12);
    IF res->>'collectionKey' <> 'discounted' OR res->>'titleAr' <> 'المخفضة' OR jsonb_array_length(res->'items') < 1 THEN
        RAISE EXCEPTION 'Unexpected discounted smart collection result: %', res;
    END IF;
    IF (res->'items'->0->'discount'->>'campaignId')::bigint <> campaign_id THEN
        RAISE EXCEPTION 'Expected campaign % in discounted smart collection, got %', campaign_id, res;
    END IF;
END;
$$;
ROLLBACK;
