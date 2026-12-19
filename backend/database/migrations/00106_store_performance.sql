-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION commerce.store_performance(subject uuid,target_store bigint,window_days integer)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    until_ts timestamptz;
    from_ts timestamptz;
    result jsonb;
BEGIN
    IF window_days IS NULL OR window_days NOT IN (7,30) THEN
        RAISE EXCEPTION 'unsupported store performance window' USING ERRCODE='22023';
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM merchants.store_owners so
        JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
        JOIN identity.identity_links l ON l.person_id=m.person_id
        JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=so.store_id AND g.revoked_at IS NULL
        WHERE so.store_id=target_store AND l.provider_subject=subject
    ) THEN
        RETURN NULL;
    END IF;
    until_ts:=statement_timestamp();
    from_ts:=until_ts-make_interval(hours=>window_days*24);
    SELECT jsonb_build_object(
        'storeId',target_store,
        'days',window_days,
        'from',from_ts,
        'until',until_ts,
        'counts',(
            SELECT jsonb_build_object(
                'pending',count(*) FILTER (WHERE o.status='pending'),
                'accepted',count(*) FILTER (WHERE o.status='accepted'),
                'ready',count(*) FILTER (WHERE o.status='ready'),
                'completed',count(*) FILTER (WHERE o.status='completed'),
                'cancelled',count(*) FILTER (WHERE o.status='cancelled'),
                'rejected',count(*) FILTER (WHERE o.status='rejected'))
            FROM commerce.orders o
            WHERE o.store_id=target_store AND o.created_at>=from_ts AND o.created_at<until_ts
        ),
        'completedSales',(
            SELECT coalesce(jsonb_agg(jsonb_build_object(
                'currency',s.currency,'orderCount',s.order_count,'totalMinor',s.total_minor) ORDER BY s.currency),'[]'::jsonb)
            FROM (
                SELECT o.currency,count(*)::bigint AS order_count,sum(o.total_minor)::bigint AS total_minor
                FROM commerce.orders o
                WHERE o.store_id=target_store AND o.status='completed'
                  AND o.created_at>=from_ts AND o.created_at<until_ts
                GROUP BY o.currency
            ) s
        ),
        'topItems',(
            SELECT coalesce(jsonb_agg(jsonb_build_object(
                'itemId',t.item_id,'title',t.title,'unit',t.unit,
                'quantity',t.quantity,'orderCount',t.order_count)
                ORDER BY t.quantity DESC,t.order_count DESC,t.item_id ASC,t.title ASC,t.unit ASC),'[]'::jsonb)
            FROM (
                SELECT oi.item_id,oi.title,oi.unit,
                       sum(oi.quantity)::bigint AS quantity,
                       count(DISTINCT o.id)::bigint AS order_count
                FROM commerce.order_items oi
                JOIN commerce.orders o ON o.id=oi.order_id
                WHERE o.store_id=target_store AND o.status='completed'
                  AND o.created_at>=from_ts AND o.created_at<until_ts
                GROUP BY oi.item_id,oi.title,oi.unit
                ORDER BY quantity DESC,order_count DESC,oi.item_id ASC,oi.title ASC,oi.unit ASC
                LIMIT 5
            ) t
        )
    ) INTO result;
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.store_performance(uuid,bigint,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION commerce.store_performance(uuid,bigint,integer) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.store_order_activity(subject uuid,target_store bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT jsonb_build_object(
        'storeId',p->'storeId',
        'from',p->'from',
        'until',p->'until',
        'counts',p->'counts')
    FROM commerce.store_performance(subject,target_store,7) AS p
    WHERE p IS NOT NULL;
$$;
-- +goose StatementEnd

-- +goose Down
-- Forward recovery preserves read-only aggregate history.
