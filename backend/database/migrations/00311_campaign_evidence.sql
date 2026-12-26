-- +goose Up
-- Keep existing grants and scoped result entry points. A refund never multiplies sales.
CREATE INDEX order_refund_reference_idx ON finance.journal_entries(reference_id)
    WHERE reference_type='order_refund';

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.create_campaign(subject uuid,target_store bigint,target_coupon bigint,
    campaign_title text,starts timestamptz,ends timestamptz,opt_in boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE c promotions.campaigns; k promotions.coupons;
BEGIN
    IF NOT promotions.owns_store(subject,target_store) THEN RETURN NULL; END IF;
    IF campaign_title IS NULL OR char_length(btrim(campaign_title)) NOT BETWEEN 1 AND 80
       OR btrim(campaign_title) ~ '[[:cntrl:]]' OR starts IS NULL OR ends IS NULL OR ends<=starts THEN
        RAISE EXCEPTION 'invalid campaign' USING ERRCODE='22023';
    END IF;
    SELECT * INTO k FROM promotions.coupons WHERE id=target_coupon AND store_id=target_store FOR SHARE;
    IF NOT FOUND THEN RETURN NULL; END IF;
    IF NOT k.active OR k.redeemed_count>=k.max_redemptions
       OR greatest(starts,k.starts_at,clock_timestamp())>=least(ends,k.expires_at) THEN
        RAISE EXCEPTION 'no usable coupon window' USING ERRCODE='22023';
    END IF;
    INSERT INTO promotions.campaigns(store_id,coupon_id,title,starts_at,ends_at,platform_opt_in)
    VALUES(target_store,target_coupon,btrim(campaign_title),starts,ends,coalesce(opt_in,false))
    RETURNING * INTO c;
    RETURN promotions.campaign_json(c);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.operator_campaigns()
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT coalesce(jsonb_agg(promotions.campaign_json(c)||jsonb_build_object('storeName',s.name,
        'eligibleNow',c.platform_opt_in AND EXISTS (
            SELECT FROM promotions.public_campaigns p JOIN merchants.published_stores m ON m.id=p.store_id
            WHERE p.id=c.id))
        ORDER BY c.id DESC),'[]'::jsonb)
    FROM promotions.campaigns c JOIN merchants.stores s ON s.id=c.store_id;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION promotions.campaign_results_data(target_store bigint,days integer)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=pg_catalog AS $$
DECLARE until_ts timestamptz:=statement_timestamp(); from_ts timestamptz; result jsonb;
BEGIN
    IF days IS NULL OR days NOT IN (7,30) THEN RAISE EXCEPTION 'invalid period' USING ERRCODE='22023'; END IF;
    from_ts:=until_ts-make_interval(hours=>days*24);
    SELECT jsonb_build_object('from',from_ts,'until',until_ts,'days',days,'rows',coalesce((
        SELECT jsonb_agg(jsonb_build_object('campaignId',r.id,'currency',r.currency,
            'completedOrders',r.orders,'salesMinor',r.sales,'discountMinor',r.discount,
            'settledOrders',r.settled_orders,'settledMinor',r.settled,
            'refundedOrders',r.refunded_orders,'refundMinor',r.refunded) ORDER BY r.id,r.currency)
        FROM (
            SELECT c.id,o.currency,count(*) orders,sum(o.total_minor)::bigint sales,
                sum(d.discount_minor)::bigint discount,
                count(s.id) settled_orders,coalesce(sum(s.amount_minor),0) settled,
                count(f.amount) refunded_orders,coalesce(sum(f.amount),0) refunded
            FROM promotions.campaigns c JOIN promotions.order_redemptions d ON d.coupon_id=c.coupon_id
            JOIN commerce.orders o ON o.id=d.order_id AND o.store_id=c.store_id
            LEFT JOIN finance.journal_entries s ON s.idempotency_key='order_settle:'||o.id::text
                AND s.reference_type='order_settle' AND s.reference_id=o.id
                AND s.currency=o.currency AND s.amount_minor=o.total_minor
            LEFT JOIN LATERAL (
                SELECT sum(j.amount_minor) amount FROM finance.journal_entries j
                WHERE j.reference_type='order_refund' AND j.reference_id=s.reference_id AND j.currency=s.currency
            ) f ON true
            WHERE (target_store IS NULL OR c.store_id=target_store) AND o.status='completed' AND d.released_at IS NULL
              AND o.created_at>=from_ts AND o.created_at<until_ts
            GROUP BY c.id,o.currency
        ) r
    ),'[]'::jsonb)) INTO result;
    RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose Down
-- Forward recovery preserves campaign commitments.
