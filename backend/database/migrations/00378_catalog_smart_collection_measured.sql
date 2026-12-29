-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.public_smart_collection(target bigint, collection_key text, page_limit integer) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' SET "TimeZone" TO 'UTC' AS $$
DECLARE items jsonb;
BEGIN
 IF target IS NULL OR target NOT BETWEEN 1 AND 9007199254740991
  OR collection_key IS NULL OR collection_key NOT IN ('newest','discounted')
  OR page_limit IS NULL OR page_limit NOT BETWEEN 1 AND 24 THEN RETURN '400'::jsonb; END IF;
 IF NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=target) THEN RETURN '404'::jsonb; END IF;
 WITH offers AS MATERIALIZED (
  SELECT i.id,i.price_minor AS price,i.currency,jsonb_build_object('kind','fixed','offer',i.offer) AS entry
  FROM catalog.public_store_items i WHERE i.store_id=target AND i.stock_qty>0
  UNION ALL
  SELECT i.id,i.price_minor,i.currency,jsonb_build_object('kind','measured','offer',v.offer)
  FROM catalog.store_items i JOIN catalog.variable_offer_terms t ON t.item_id=i.id
  CROSS JOIN LATERAL (SELECT catalog.public_variable_offer(target,i.id) AS offer OFFSET 0) v
  WHERE i.store_id=target AND i.available AND v.offer IS NOT NULL
 ), ranked AS (
  SELECT o.*,d.discount,d.amount
  FROM offers o
  LEFT JOIN LATERAL (
   SELECT jsonb_build_object('campaignId',c.id,'campaignTitle',c.title,'code',c.code,
    'discountType',c.discount_type,'discountValue',c.discount_value,
    'estimatedDiscountMinor',amount.value,'estimatedPriceMinor',o.price-amount.value) AS discount,
    amount.value AS amount
   FROM promotions.public_campaigns c
   CROSS JOIN LATERAL (SELECT least(o.price,CASE WHEN c.discount_type='percent_bps'
    THEN promotions.percent_discount_minor(o.price,c.discount_value) ELSE c.discount_value END) AS value) amount
   WHERE collection_key='discounted' AND c.store_id=target AND o.price>=c.min_subtotal_minor
    AND (c.discount_type='percent_bps' OR (c.discount_type='fixed_minor' AND c.currency=o.currency))
    AND amount.value>0
   ORDER BY amount.value DESC,c.id DESC LIMIT 1
  ) d ON true
  WHERE collection_key='newest' OR d.amount IS NOT NULL
  ORDER BY CASE WHEN collection_key='discounted' THEN d.amount END DESC NULLS LAST,o.id DESC
  LIMIT page_limit
 )
 SELECT coalesce(jsonb_agg(jsonb_build_object('entry',entry,'discount',discount)
  ORDER BY CASE WHEN collection_key='discounted' THEN amount END DESC NULLS LAST,id DESC),'[]'::jsonb)
 INTO items FROM ranked;
 RETURN jsonb_build_object('storeId',target,'collectionKey',collection_key,
  'titleAr',CASE WHEN collection_key='newest' THEN 'الأحدث' ELSE 'المخفضة' END,'items',items);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.public_smart_collection(target bigint, collection_key text, page_limit integer) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.public_smart_collection(target bigint, collection_key text, page_limit integer) TO scope_runtime;
