-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.inspected_wallet_refund_candidate(target_order bigint,target_item bigint) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT CASE WHEN EXISTS(SELECT FROM promotions.order_redemptions WHERE order_id=target_order AND discount_type='buy_x_get_y')
  OR EXISTS(SELECT FROM commerce.order_item_removal_proposals p
   JOIN commerce.order_item_removal_decisions d ON d.proposal_id=p.id AND d.accepted WHERE p.order_id=target_order)
  THEN finance.adjusted_wallet_refund_candidate(target_order,target_item,false)
  ELSE finance.unadjusted_inspected_wallet_refund_candidate(target_order,target_item) END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.inspected_wallet_refund_candidate(target_order bigint,target_item bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.partial_inspected_wallet_refund_candidate(target_order bigint,target_item bigint) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT CASE WHEN EXISTS(SELECT FROM promotions.order_redemptions WHERE order_id=target_order AND discount_type='buy_x_get_y')
  OR EXISTS(SELECT FROM commerce.order_item_removal_proposals p
   JOIN commerce.order_item_removal_decisions d ON d.proposal_id=p.id AND d.accepted WHERE p.order_id=target_order)
  THEN finance.adjusted_wallet_refund_candidate(target_order,target_item,true)
  ELSE finance.unadjusted_partial_inspected_wallet_refund_candidate(target_order,target_item) END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.partial_inspected_wallet_refund_candidate(target_order bigint,target_item bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.return_captured_coupon_snapshot(target_order bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE
    SET search_path TO 'pg_catalog'
    SET "TimeZone" TO 'UTC'
    AS $_$
DECLARE
    o commerce.orders%ROWTYPE; coupon promotions.order_redemptions%ROWTYPE;
    n bigint; gross numeric; exact_lines boolean; lines jsonb; expected_discount bigint;
BEGIN
    SELECT * INTO coupon FROM promotions.order_redemptions WHERE order_id=target_order;
    IF NOT FOUND THEN RETURN NULL; END IF;
    SELECT * INTO o FROM commerce.orders WHERE id=target_order;
    IF NOT FOUND THEN RAISE EXCEPTION 'Invalid captured coupon evidence' USING ERRCODE='23514'; END IF;
    SELECT count(*),sum(line_total_minor::numeric),
        bool_and(unit_price_minor::numeric*quantity=line_total_minor),
        jsonb_agg(jsonb_build_object('itemId',item_id,'title',title,'unit',unit,
          'unitPriceMinor',unit_price_minor,'quantity',quantity,'lineTotalMinor',line_total_minor) ORDER BY item_id)
    INTO n,gross,exact_lines,lines FROM commerce.order_items WHERE order_id=o.id;
    IF coupon.discount_type='buy_x_get_y' THEN
      SELECT sum((v->>'discountMinor')::numeric)::bigint INTO expected_discount
       FROM promotions.order_quantity_allocations a CROSS JOIN LATERAL jsonb_array_elements(a.allocation) v WHERE a.order_id=target_order;
    ELSE
    expected_discount:=CASE
      WHEN coupon.discount_type='fixed_minor' THEN least(coupon.discount_value,coupon.subtotal_minor)
      WHEN coupon.discount_type='percent_bps' AND coupon.discount_value BETWEEN 1 AND 10000
        THEN least(promotions.percent_discount_minor(coupon.subtotal_minor,coupon.discount_value),coupon.subtotal_minor)
      ELSE NULL END;
    END IF;
    IF n<1 OR n>50 OR exact_lines IS DISTINCT FROM true
      OR coupon.store_id IS DISTINCT FROM o.store_id OR coupon.currency IS DISTINCT FROM o.currency
      OR coupon.funding_source IS DISTINCT FROM 'merchant' OR coupon.released_at IS NOT NULL
      OR NOT EXISTS (SELECT FROM promotions.coupons c WHERE c.id=coupon.coupon_id
            AND c.store_id=o.store_id AND c.code=coupon.code)
      OR coupon.code !~ '^[A-Z0-9_-]{3,32}$'
      OR coupon.subtotal_minor NOT BETWEEN 0 AND 9007199254740991
      OR coupon.discount_value NOT BETWEEN 1 AND 9007199254740991
      OR coupon.subtotal_minor::numeric IS DISTINCT FROM gross
      OR coupon.final_total_minor IS DISTINCT FROM o.total_minor
      OR coupon.discount_minor IS DISTINCT FROM expected_discount
      OR coupon.discount_minor::numeric IS DISTINCT FROM gross-o.total_minor
    THEN RAISE EXCEPTION 'Invalid captured coupon evidence' USING ERRCODE='23514'; END IF;
    RETURN jsonb_build_object('coupon',to_jsonb(coupon),'lines',lines,'projection',jsonb_build_object(
      'orderId',o.id,'storeId',o.store_id,'couponId',coupon.coupon_id,
      'code',coupon.code,'title',coupon.title,'redeemedAt',coupon.redeemed_at,'fundingSource',coupon.funding_source,'currency',coupon.currency,
      'discountType',coupon.discount_type,'discountValue',coupon.discount_value,
      'subtotalMinor',coupon.subtotal_minor,'discountMinor',coupon.discount_minor,
      'finalTotalMinor',coupon.final_total_minor,'lineCount',n,'lines',lines)
       || CASE WHEN coupon.discount_type='buy_x_get_y' THEN (SELECT jsonb_build_object('quantityAllocations',a.allocation,'quantityFingerprint',a.fingerprint)
         FROM promotions.order_quantity_allocations a WHERE a.order_id=target_order) ELSE '{}'::jsonb END)
      || CASE WHEN coupon.discount_type='buy_x_get_y' THEN jsonb_build_object('quantityAllocation',
         (SELECT to_jsonb(a) FROM promotions.order_quantity_allocations a WHERE a.order_id=target_order)) ELSE '{}'::jsonb END;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.return_captured_coupon_snapshot(target_order bigint) FROM PUBLIC;
