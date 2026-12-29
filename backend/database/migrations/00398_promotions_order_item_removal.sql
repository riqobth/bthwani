-- +goose Up
-- Checkout redemption and consumed campaign budget remain historical facts.
CREATE TABLE promotions.order_item_adjustments (
 proposal_id uuid PRIMARY KEY REFERENCES commerce.order_item_removal_proposals(id),
 order_id bigint NOT NULL REFERENCES promotions.order_redemptions(order_id),
 original_discount_minor bigint NOT NULL CHECK(original_discount_minor>=0),
 effective_discount_minor bigint NOT NULL CHECK(effective_discount_minor BETWEEN 0 AND original_discount_minor),
 funding_source text NOT NULL CHECK(funding_source='merchant'),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

-- +goose StatementBegin
CREATE FUNCTION promotions.order_item_removal_economics(target_order bigint, remaining_subtotal bigint) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE r promotions.order_redemptions%ROWTYPE; o commerce.orders%ROWTYPE; gross numeric; expected_discount bigint;
BEGIN
 SELECT * INTO o FROM commerce.orders WHERE id=target_order;
 IF NOT FOUND OR remaining_subtotal IS NULL OR remaining_subtotal<0 THEN RETURN NULL; END IF;
 SELECT coalesce(sum(line_total_minor::numeric),0) INTO gross FROM commerce.order_items WHERE order_id=target_order;
 IF gross>9007199254740991 OR remaining_subtotal>gross THEN RETURN NULL; END IF;
 SELECT * INTO r FROM promotions.order_redemptions WHERE order_id=target_order;
 IF NOT FOUND THEN
  IF gross<>o.total_minor THEN RETURN NULL; END IF;
  RETURN jsonb_build_object('discountMinor',0,'couponId',NULL,'fundingSource',NULL);
 END IF;
 expected_discount:=CASE WHEN r.discount_type='fixed_minor' THEN least(r.discount_value,r.subtotal_minor)
   WHEN r.discount_type='percent_bps' AND r.discount_value BETWEEN 1 AND 10000
   THEN least(promotions.percent_discount_minor(r.subtotal_minor,r.discount_value),r.subtotal_minor) END;
 IF r.released_at IS NOT NULL OR r.store_id<>o.store_id OR r.currency<>o.currency
   OR r.funding_source<>'merchant' OR r.subtotal_minor<>gross
   OR r.final_total_minor<>o.total_minor OR r.discount_minor IS DISTINCT FROM expected_discount
   OR NOT EXISTS(SELECT FROM promotions.coupons c WHERE c.id=r.coupon_id AND c.store_id=r.store_id AND c.code=r.code)
 THEN RETURN NULL; END IF;
 -- Reprice the unfulfilled lines using the captured coupon terms. The
 -- payer reviews this exact total before any adjustment is applied.
 expected_discount:=CASE WHEN r.discount_type='fixed_minor' THEN least(r.discount_value,remaining_subtotal)
   WHEN r.discount_type='percent_bps' THEN least(promotions.percent_discount_minor(remaining_subtotal,r.discount_value),remaining_subtotal) END;
 IF expected_discount IS NULL OR expected_discount>r.discount_minor THEN RETURN NULL; END IF;
 RETURN jsonb_build_object('discountMinor',expected_discount,
   'couponId',r.coupon_id,'fundingSource',r.funding_source,'originalDiscountMinor',r.discount_minor,
   'campaignId',r.campaign_id);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.order_item_removal_economics(target_order bigint, remaining_subtotal bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.apply_order_item_adjustment(target_order bigint, proposal uuid, quote jsonb) RETURNS void
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE r promotions.order_redemptions%ROWTYPE; econ jsonb;
BEGIN
 SELECT * INTO r FROM promotions.order_redemptions WHERE order_id=target_order FOR UPDATE;
 IF NOT FOUND THEN
  IF (quote->>'discountMinor')::bigint IS DISTINCT FROM 0::bigint THEN
   RAISE EXCEPTION 'Missing coupon evidence' USING ERRCODE='23514';
  END IF;
  RETURN;
 END IF;
 PERFORM 1 FROM promotions.coupons WHERE id=r.coupon_id FOR SHARE;
 IF r.campaign_id IS NOT NULL THEN PERFORM 1 FROM promotions.campaigns WHERE id=r.campaign_id FOR SHARE; END IF;
 econ:=promotions.order_item_removal_economics(target_order,(quote->>'subtotalMinor')::bigint);
 IF econ IS NULL OR (econ->>'discountMinor')::bigint IS DISTINCT FROM (quote->>'discountMinor')::bigint
    OR econ IS DISTINCT FROM quote->'promotion' THEN
  RAISE EXCEPTION 'Coupon adjustment evidence changed' USING ERRCODE='23514';
 END IF;
 INSERT INTO promotions.order_item_adjustments(proposal_id,order_id,original_discount_minor,effective_discount_minor,funding_source)
 VALUES(proposal,target_order,r.discount_minor,(econ->>'discountMinor')::bigint,r.funding_source);
 -- The order still uses its redemption. Budget remains consumed until an eligible
 -- cancellation confirms the financial reversal and releases the original amount.
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.apply_order_item_adjustment(target_order bigint, proposal uuid, quote jsonb) FROM PUBLIC;

-- Accepted promotion adjustments must match the immutable redemption and consent.
-- +goose StatementBegin
CREATE FUNCTION promotions.order_item_adjustment_evidence(target_order bigint) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT NOT EXISTS (
  SELECT FROM commerce.order_item_removal_proposals p
  JOIN commerce.order_item_removal_decisions d ON d.proposal_id=p.id AND d.accepted
  LEFT JOIN promotions.order_redemptions r ON r.order_id=p.order_id
  LEFT JOIN promotions.order_item_adjustments a ON a.proposal_id=p.id
  WHERE p.order_id=target_order AND CASE WHEN r.order_id IS NULL THEN
    a.proposal_id IS NOT NULL OR (p.quote->>'discountMinor')::bigint IS DISTINCT FROM 0::bigint
   ELSE a.proposal_id IS NULL OR a.order_id<>r.order_id
    OR a.original_discount_minor<>r.discount_minor OR a.funding_source<>r.funding_source
    OR a.effective_discount_minor IS DISTINCT FROM (p.quote->>'discountMinor')::bigint END
 );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.order_item_adjustment_evidence(target_order bigint) FROM PUBLIC;

-- Campaign results reflect effective sales and discounts. Budget remains the original consumed amount.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.campaign_results_data(target_store bigint, days integer) RETURNS jsonb
    LANGUAGE plpgsql STABLE
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE until_ts timestamptz:=statement_timestamp(); from_ts timestamptz; result jsonb;
BEGIN
 IF days IS NULL OR days NOT IN (7,30) THEN RAISE EXCEPTION 'invalid period' USING ERRCODE='22023'; END IF;
 from_ts:=until_ts-make_interval(hours=>days*24);
 WITH cohort AS (
  SELECT c.id campaign_id,o.id order_id,true coupon,false linked,eco.discount_minor
  FROM promotions.campaigns c JOIN promotions.order_redemptions d ON d.coupon_id=c.coupon_id
  JOIN commerce.orders o ON o.id=d.order_id AND o.store_id=c.store_id
  JOIN commerce.effective_order_economics eco ON eco.order_id=o.id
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
  SELECT x.*,o.currency,eco.total_minor,o.customer_person_id,
   s.id settlement_id,coalesce(f.refunded,0) refunded,coalesce(r.revenue,0)+coalesce(fr.revenue,0) revenue,
   EXISTS(SELECT FROM commerce.orders earlier WHERE earlier.customer_person_id=o.customer_person_id
    AND earlier.store_id=o.store_id AND earlier.status='completed'
    AND (earlier.created_at,earlier.id)<(o.created_at,o.id)) is_returning
  FROM orders x JOIN commerce.orders o ON o.id=x.order_id
  JOIN commerce.effective_order_economics eco ON eco.order_id=o.id
  LEFT JOIN finance.journal_entries s ON s.idempotency_key='order_settle:'||o.id::text
   AND s.reference_type='order_settle' AND s.reference_id=o.id AND s.currency=o.currency AND s.amount_minor=eco.total_minor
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
