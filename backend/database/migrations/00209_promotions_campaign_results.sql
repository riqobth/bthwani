-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION promotions.campaign_results(subject uuid, target_store bigint, days integer) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT CASE WHEN target_store IS NOT NULL AND promotions.owns_store(subject,target_store) THEN (
  SELECT jsonb_set(report,'{rows}',coalesce((
   SELECT jsonb_agg(value||'{"platformRevenueMinor":null}'::jsonb ORDER BY ordinal)
   FROM jsonb_array_elements(report->'rows') WITH ORDINALITY AS row(value,ordinal)
  ),'[]'::jsonb)) FROM (SELECT promotions.campaign_results_data(target_store,days) report) data
 ) ELSE NULL END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.campaign_results(subject uuid, target_store bigint, days integer) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.campaign_results(subject uuid, target_store bigint, days integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.campaign_results_data(target_store bigint, days integer) RETURNS jsonb
    LANGUAGE plpgsql STABLE
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE until_ts timestamptz:=statement_timestamp(); from_ts timestamptz; result jsonb;
BEGIN
 IF days IS NULL OR days NOT IN (7,30) THEN RAISE EXCEPTION 'invalid period' USING ERRCODE='22023'; END IF;
 from_ts:=until_ts-make_interval(hours=>days*24);
 WITH cohort AS (
  SELECT c.id campaign_id,o.id order_id,true coupon,false linked,d.discount_minor
  FROM promotions.campaigns c JOIN promotions.order_redemptions d ON d.coupon_id=c.coupon_id
  JOIN commerce.orders o ON o.id=d.order_id AND o.store_id=c.store_id
  WHERE (target_store IS NULL OR c.store_id=target_store) AND o.status='completed'
   AND d.released_at IS NULL AND o.created_at>=from_ts AND o.created_at<until_ts
  UNION ALL
  SELECT c.id,o.id,false,true,0::bigint
  FROM commerce.checkout_attempts a JOIN commerce.orders o
    ON o.request_id=a.request_id AND o.customer_person_id=a.customer_person_id
  JOIN promotions.campaigns c ON c.store_id=o.store_id AND c.id=CASE
   WHEN jsonb_typeof(a.reviewed_body->'campaignId')='number'
    AND a.reviewed_body->>'campaignId' ~ '^[1-9][0-9]{0,15}$'
   THEN (a.reviewed_body->>'campaignId')::bigint END
  WHERE (target_store IS NULL OR c.store_id=target_store) AND o.status='completed'
   AND a.reviewed_body->>'storeId'=o.store_id::text
   AND o.created_at>=from_ts AND o.created_at<until_ts
 ), orders AS (
  SELECT campaign_id,order_id,bool_or(coupon) coupon,bool_or(linked) linked,sum(discount_minor) discount
  FROM cohort GROUP BY campaign_id,order_id
 ), evidence AS (
  SELECT x.*,o.currency,o.total_minor,o.customer_person_id,
   s.id settlement_id,coalesce(f.refunded,0) refunded,coalesce(r.revenue,0)+coalesce(fr.revenue,0) revenue,
   EXISTS(SELECT FROM commerce.orders earlier WHERE earlier.customer_person_id=o.customer_person_id
    AND earlier.store_id=o.store_id AND earlier.status='completed'
    AND (earlier.created_at,earlier.id)<(o.created_at,o.id)) is_returning
  FROM orders x JOIN commerce.orders o ON o.id=x.order_id
  LEFT JOIN finance.journal_entries s ON s.idempotency_key='order_settle:'||o.id::text
   AND s.reference_type='order_settle' AND s.reference_id=o.id AND s.currency=o.currency AND s.amount_minor=o.total_minor
  LEFT JOIN LATERAL (
   SELECT sum(j.amount_minor) refunded FROM finance.journal_entries j
   WHERE j.reference_type='order_refund' AND j.reference_id=o.id AND j.currency=o.currency
  ) f ON s.id IS NOT NULL
  LEFT JOIN LATERAL (
   SELECT sum(p.amount_minor) revenue FROM finance.postings p JOIN finance.accounts a ON a.id=p.account_id
   WHERE p.entry_id=s.id AND a.owner_type='platform' AND a.owner_id=0 AND a.account_kind='revenue'
    AND a.currency=o.currency
  ) r ON true
  LEFT JOIN LATERAL (
   SELECT sum(p.amount_minor) revenue FROM finance.journal_entries j JOIN finance.postings p ON p.entry_id=j.id
   JOIN finance.accounts a ON a.id=p.account_id
   WHERE s.id IS NOT NULL AND j.reference_type='order_refund' AND j.reference_id=o.id AND j.currency=o.currency
    AND a.owner_type='platform' AND a.owner_id=0 AND a.account_kind='revenue' AND a.currency=o.currency
  ) fr ON true
 ), totals AS (
  SELECT campaign_id,currency,count(*) FILTER(WHERE coupon) completed,
   coalesce(sum(total_minor) FILTER(WHERE coupon),0) sales,coalesce(sum(discount) FILTER(WHERE coupon),0) discount,
   count(settlement_id) FILTER(WHERE coupon) settled,coalesce(sum(total_minor) FILTER(WHERE coupon AND settlement_id IS NOT NULL),0) settled_minor,
   count(*) FILTER(WHERE coupon AND refunded>0) refunded_orders,coalesce(sum(refunded) FILTER(WHERE coupon),0) refund_minor,
   count(*) FILTER(WHERE linked) linked_orders,
   count(DISTINCT customer_person_id) FILTER(WHERE coupon AND is_returning) returning_customers,
   coalesce(sum(revenue) FILTER(WHERE coupon),0) platform_revenue
  FROM evidence GROUP BY campaign_id,currency
 )
 SELECT jsonb_build_object('from',from_ts,'until',until_ts,'days',days,'rows',coalesce(jsonb_agg(
  jsonb_build_object('campaignId',campaign_id,'currency',currency,'completedOrders',completed,
   'salesMinor',sales,'discountMinor',discount,'settledOrders',settled,'settledMinor',settled_minor,
   'refundedOrders',refunded_orders,'refundMinor',refund_minor,'linkedOrders',linked_orders,
   'returningCustomers',returning_customers,'platformRevenueMinor',platform_revenue)
   ORDER BY campaign_id,currency),'[]'::jsonb)) INTO result FROM totals;
 RETURN result;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.campaign_results_data(target_store bigint, days integer) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.operator_campaign_results(subject uuid, days integer) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT CASE WHEN EXISTS (
        SELECT 1 FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
        WHERE l.provider_subject=subject AND o.state='active'
    ) THEN promotions.campaign_results_data(NULL,days) ELSE NULL END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.operator_campaign_results(subject uuid, days integer) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.operator_campaign_results(subject uuid, days integer) TO scope_runtime;
