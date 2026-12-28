-- +goose Up
-- Decision #287: Dynamic storefront smart collections ('newest' and 'discounted') computed from eligible offers.
-- Reuses catalog.public_store_items and promotions.public_campaigns as single sources of truth.

-- +goose StatementBegin
CREATE FUNCTION catalog.public_smart_collection(target bigint, collection_key text, page_limit integer) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    SET "TimeZone" TO 'UTC'
    AS $$
DECLARE
    items jsonb;
    title_ar text;
BEGIN
    IF target IS NULL OR target NOT BETWEEN 1 AND 9007199254740991
        OR collection_key IS NULL OR collection_key NOT IN ('newest', 'discounted')
        OR page_limit IS NULL OR page_limit NOT BETWEEN 1 AND 24 THEN
        RETURN '400'::jsonb;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM merchants.published_stores WHERE id = target) THEN
        RETURN '404'::jsonb;
    END IF;

    IF collection_key = 'newest' THEN
        title_ar := 'الأحدث';
        SELECT coalesce(jsonb_agg(
            jsonb_build_object(
                'offer', page.offer,
                'discount', NULL::jsonb
            ) ORDER BY page.id DESC
        ), '[]'::jsonb)
        INTO items
        FROM (
            SELECT i.id, i.offer
            FROM catalog.public_store_items i
            WHERE i.store_id = target
              AND i.stock_qty > 0
            ORDER BY i.id DESC
            LIMIT page_limit
        ) page;
    ELSE
        title_ar := 'المخفضة';
        SELECT coalesce(jsonb_agg(
            jsonb_build_object(
                'offer', page.offer,
                'discount', jsonb_build_object(
                    'campaignId', page.campaign_id,
                    'campaignTitle', page.campaign_title,
                    'code', page.code,
                    'discountType', page.discount_type,
                    'discountValue', page.discount_value,
                    'estimatedDiscountMinor', page.est_discount,
                    'estimatedPriceMinor', greatest(0, page.price_minor - page.est_discount)
                )
            ) ORDER BY page.est_discount DESC, page.id DESC
        ), '[]'::jsonb)
        INTO items
        FROM (
            SELECT i.id,
                   i.offer,
                   i.price_minor,
                   best.campaign_id,
                   best.campaign_title,
                   best.code,
                   best.discount_type,
                   best.discount_value,
                   best.est_discount
            FROM catalog.public_store_items i
            JOIN LATERAL (
                SELECT c.id AS campaign_id,
                       c.title AS campaign_title,
                       c.code,
                       c.discount_type,
                       c.discount_value,
                       least(
                           i.price_minor,
                           CASE
                               WHEN c.discount_type = 'percent_bps'
                                   THEN (i.price_minor * c.discount_value) / 10000
                               ELSE c.discount_value
                           END
                       ) AS est_discount
                FROM promotions.public_campaigns c
                WHERE c.store_id = target
                  AND i.price_minor >= c.min_subtotal_minor
                  AND (
                      c.discount_type = 'percent_bps'
                      OR (c.discount_type = 'fixed_minor' AND c.currency = i.currency)
                  )
                  AND least(
                      i.price_minor,
                      CASE
                          WHEN c.discount_type = 'percent_bps'
                              THEN (i.price_minor * c.discount_value) / 10000
                          ELSE c.discount_value
                      END
                  ) > 0
                ORDER BY est_discount DESC, c.id DESC
                LIMIT 1
            ) best ON true
            WHERE i.store_id = target
              AND i.stock_qty > 0
            ORDER BY best.est_discount DESC, i.id DESC
            LIMIT page_limit
        ) page;
    END IF;

    RETURN jsonb_build_object(
        'storeId', target,
        'collectionKey', collection_key,
        'titleAr', title_ar,
        'items', items
    );
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_smart_collection(target bigint, collection_key text, page_limit integer) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_smart_collection(target bigint, collection_key text, page_limit integer) TO scope_runtime;
