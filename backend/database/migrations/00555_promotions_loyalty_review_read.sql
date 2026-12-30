-- +goose Up
-- Operators may inspect unresolved loyalty evidence through the owning domain.
-- Customer identity and private order details are deliberately excluded.
-- +goose StatementBegin
CREATE FUNCTION promotions.read_loyalty_review_page(subject uuid, before_order bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result jsonb;
BEGIN
 PERFORM promotions.loyalty_program_actor(subject,'platform',NULL);
 IF before_order IS NOT NULL AND before_order NOT BETWEEN 1 AND 9007199254740991 THEN
  RAISE EXCEPTION 'invalid review cursor' USING ERRCODE='22023';
 END IF;
 WITH grouped AS (
  SELECT order_id,store_id,currency,goods_subtotal_minor,discount_minor,candidate_revision_ids,
   array_agg(DISTINCT reason ORDER BY reason) AS reasons,
   coalesce(sum(shortfall_points::numeric),0)::bigint AS shortfall_points,count(*) AS review_count
  FROM promotions.loyalty_review_queue
  WHERE before_order IS NULL OR order_id<before_order
  GROUP BY order_id,store_id,currency,goods_subtotal_minor,discount_minor,candidate_revision_ids
  ORDER BY order_id DESC LIMIT 101
 ), numbered AS (
  SELECT *,row_number() OVER(ORDER BY order_id DESC) AS position FROM grouped
 )
 SELECT jsonb_build_object(
  'items',coalesce(jsonb_agg(jsonb_build_object(
    'orderId',order_id,'storeId',store_id,'currency',currency,
    'goodsSubtotalMinor',goods_subtotal_minor,'discountMinor',discount_minor,
    'candidateRevisionIds',candidate_revision_ids,'reasons',reasons,
    'shortfallPoints',shortfall_points,'reviewCount',review_count
  ) ORDER BY order_id DESC) FILTER(WHERE position<=100),'[]'::jsonb),
  'nextBeforeOrderId',CASE WHEN count(*)>100 THEN max(order_id) FILTER(WHERE position=100) ELSE NULL END
 ) INTO result FROM numbered;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.read_loyalty_review_page(subject uuid, before_order bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.read_loyalty_review_page(subject uuid, before_order bigint) TO scope_runtime;
