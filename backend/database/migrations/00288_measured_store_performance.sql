-- +goose Up
-- Measured order-line quantities are priced lots. Report their immutable physical demand.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.store_performance(subject uuid,target_store bigint,window_days integer)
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
            SELECT coalesce(jsonb_agg(
                jsonb_build_object('itemId',t.item_id,'title',t.title,'unit',t.unit,
                    'quantity',t.quantity,'orderCount',t.order_count)
                || CASE WHEN t.kind IS NULL THEN '{}'::jsonb
                        ELSE jsonb_build_object('measurementKind',t.kind) END
                ORDER BY t.order_count DESC,t.item_id ASC,t.title ASC,t.unit ASC,t.kind ASC
            ),'[]'::jsonb)
            FROM (
                SELECT oi.item_id,oi.title,
                       CASE WHEN mq.kind IS NULL THEN oi.unit
                            ELSE inventory.measured_base_unit(mq.kind) END AS unit,
                       mq.kind,
                       sum(CASE WHEN mq.kind IS NULL THEN oi.quantity
                                ELSE mq.requested_base END)::bigint AS quantity,
                       count(DISTINCT o.id)::bigint AS order_count
                FROM commerce.order_items oi
                JOIN commerce.orders o ON o.id=oi.order_id
                LEFT JOIN commerce.order_measured_quantities mq
                  ON mq.order_id=oi.order_id AND mq.item_id=oi.item_id
                WHERE o.store_id=target_store AND o.status='completed'
                  AND o.created_at>=from_ts AND o.created_at<until_ts
                GROUP BY oi.item_id,oi.title,
                         CASE WHEN mq.kind IS NULL THEN oi.unit
                              ELSE inventory.measured_base_unit(mq.kind) END,
                         mq.kind
                ORDER BY order_count DESC,oi.item_id ASC,oi.title ASC,unit ASC,mq.kind ASC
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

-- +goose Down
-- Forward recovery retains the authorized read model.
