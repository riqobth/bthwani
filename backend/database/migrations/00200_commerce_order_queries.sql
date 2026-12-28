-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION commerce.customer_order_page_ids(subject uuid, requested_state text, before_id bigint) RETURNS bigint[]
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT coalesce(array_agg(page.id ORDER BY page.id DESC),'{}'::bigint[])
    FROM (
        SELECT o.id FROM identity.identity_links l
        JOIN commerce.orders o ON o.customer_person_id=l.person_id
        WHERE l.provider_subject=subject
          AND (before_id IS NULL OR o.id<before_id)
          AND CASE requested_state
            WHEN 'all' THEN true
            WHEN 'active' THEN o.status IN ('pending','accepted','ready')
            WHEN 'past' THEN o.status IN ('completed','cancelled','rejected')
            ELSE false END
        ORDER BY o.id DESC LIMIT 21
    ) page;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.customer_order_page_ids(subject uuid, requested_state text, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.customer_order_page_ids(subject uuid, requested_state text, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.operator_platform_analytics(window_days integer) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    until_ts timestamptz;
    from_ts timestamptz;
    result jsonb;
BEGIN
    IF window_days IS NULL OR window_days NOT IN (7,30) THEN
        RAISE EXCEPTION 'unsupported platform analytics window' USING ERRCODE='22023';
    END IF;
    until_ts:=statement_timestamp();
    from_ts:=until_ts-make_interval(hours=>window_days*24);
    SELECT jsonb_build_object(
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
            WHERE o.created_at>=from_ts AND o.created_at<until_ts
        ),
        'completedSales',(
            SELECT coalesce(jsonb_agg(jsonb_build_object(
                'currency',s.currency,'orderCount',s.order_count,'totalMinor',s.total_minor) ORDER BY s.currency),'[]'::jsonb)
            FROM (
                SELECT o.currency,count(*)::bigint AS order_count,sum(o.total_minor)::bigint AS total_minor
                FROM commerce.orders o
                WHERE o.status='completed'
                  AND o.created_at>=from_ts AND o.created_at<until_ts
                GROUP BY o.currency
            ) s
        ),
        'topStores',(
            SELECT coalesce(jsonb_agg(jsonb_build_object(
                'storeId',t.store_id,
                'storeName',t.store_name,
                'completedOrders',t.completed_orders,
                'currency',t.currency,
                'totalMinor',t.total_minor)
                ORDER BY t.completed_orders DESC,t.store_id ASC,t.currency ASC),'[]'::jsonb)
            FROM (
                SELECT o.store_id,
                       s.name AS store_name,
                       count(*)::bigint AS completed_orders,
                       o.currency,
                       sum(o.total_minor)::bigint AS total_minor
                FROM commerce.orders o
                JOIN merchants.stores s ON s.id=o.store_id
                WHERE o.status='completed'
                  AND o.created_at>=from_ts AND o.created_at<until_ts
                GROUP BY o.store_id,s.name,o.currency
                ORDER BY completed_orders DESC,o.store_id ASC,o.currency ASC
                LIMIT 5
            ) t
        ),
        'platform',jsonb_build_object(
            'publishedStores',(SELECT count(*)::bigint FROM merchants.published_stores),
            'pendingStores',(SELECT count(*)::bigint FROM operators.submitted_stores),
            'activeCaptains',(SELECT count(*)::bigint FROM fulfillment.captains WHERE active),
            'openSupportCases',(SELECT count(*)::bigint FROM support.cases WHERE state='open'),
            'unsettledOrders',(SELECT count(*)::bigint FROM finance.operator_unsettled_orders)
        )
    ) INTO result;
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.operator_platform_analytics(window_days integer) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.operator_platform_analytics(window_days integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.store_order_activity(subject uuid, target_store bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
        'storeId',p->'storeId',
        'from',p->'from',
        'until',p->'until',
        'counts',p->'counts')
    FROM commerce.store_performance(subject,target_store,7) AS p
    WHERE p IS NOT NULL;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.store_order_activity(subject uuid, target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.store_order_activity(subject uuid, target_store bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.store_order_attention(subject uuid, target_store bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    SET "TimeZone" TO 'UTC'
    AS $$
    WITH permitted AS MATERIALIZED (
        SELECT EXISTS (SELECT 1 FROM merchants.owner_availability
            WHERE provider_subject=subject AND store_id=target_store) AS allowed
    ), candidates AS (
        SELECT o.id FROM commerce.orders o
        WHERE (SELECT allowed FROM permitted) AND o.store_id=target_store
          AND o.status IN ('pending','accepted','ready')
        UNION
        SELECT o.id FROM commerce.orders o JOIN commerce.after_delivery_reviews r ON r.order_id=o.id
        WHERE (SELECT allowed FROM permitted) AND o.store_id=target_store AND o.status='completed'
          AND r.acknowledged_at IS NULL
        UNION
        SELECT o.id FROM commerce.orders o JOIN commerce.return_inspections r ON r.order_id=o.id
        WHERE (SELECT allowed FROM permitted) AND o.store_id=target_store AND o.status='completed'
          AND r.inspected_at IS NULL
    ), classified AS (
        SELECT o.id, CASE
            WHEN o.status='pending' THEN 'accept'
            WHEN o.status='ready' AND o.delivery_status='assigned' THEN 'custody'
            WHEN o.status='completed' AND o.after_delivery_review IS NOT NULL
              AND o.after_delivery_review->>'acknowledgedAt' IS NULL THEN 'report'
            WHEN o.status='completed' AND o.after_delivery_review->>'acknowledgedAt' IS NOT NULL
              AND o.after_delivery_review->>'reason'<>'missing_item'
              AND EXISTS (SELECT 1 FROM commerce.return_inspections r WHERE r.order_id=o.id AND r.inspected_at IS NULL)
              THEN 'inspect'
            WHEN o.status='accepted' THEN 'prepare'
            WHEN o.status='ready' AND o.handover_method='pickup' AND o.delivery_status='' THEN 'pickup'
            WHEN o.status='ready' AND o.handover_method='delivery' AND o.delivery_source='bthwani'
              AND o.delivery_status IN ('','expired','withdrawn') THEN 'dispatch'
        END AS reason
        FROM candidates c JOIN commerce.store_orders o ON o.id=c.id
        WHERE o.provider_subject=subject AND o.store_id=target_store
    ), ranked AS (
        SELECT id,reason,array_position(ARRAY['accept','custody','report','inspect','prepare','pickup','dispatch'],reason) AS priority
        FROM classified WHERE reason IS NOT NULL
        ORDER BY priority,id LIMIT 6
    ), shown AS (
        SELECT * FROM ranked ORDER BY priority,id LIMIT 5
    )
    SELECT CASE WHEN (SELECT allowed FROM permitted) THEN jsonb_build_object(
        'storeId',target_store,'asOf',statement_timestamp(),
        'items',coalesce((SELECT jsonb_agg(jsonb_build_object('orderId',id,'reason',reason)
            ORDER BY priority,id) FROM shown),'[]'::jsonb),
        'more',(SELECT count(*)>5 FROM ranked)
    ) END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.store_order_attention(subject uuid, target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.store_order_attention(subject uuid, target_store bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.store_order_page_ids(subject uuid, target_store bigint, requested_state text, before_id bigint) RETURNS bigint[]
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    WITH owned AS MATERIALIZED (
        SELECT EXISTS (
            SELECT 1 FROM merchants.store_owners so
            JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
            JOIN identity.identity_links l ON l.person_id=m.person_id
            JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=so.store_id AND g.revoked_at IS NULL
            WHERE so.store_id=target_store AND l.provider_subject=subject
        ) AS allowed
    ), candidates AS (
        (SELECT o.id FROM commerce.orders o
        WHERE (SELECT allowed FROM owned) AND o.store_id=target_store AND (before_id IS NULL OR o.id<before_id)
          AND CASE requested_state
            WHEN 'all' THEN true
            WHEN 'pending' THEN o.status='pending'
            WHEN 'active' THEN o.status IN ('pending','accepted','ready')
            WHEN 'past' THEN o.status IN ('completed','cancelled','rejected')
            ELSE false END
        ORDER BY o.id DESC LIMIT 21)
        UNION ALL
        (SELECT o.id FROM commerce.orders o
        JOIN (
            SELECT order_id FROM commerce.after_delivery_reviews WHERE acknowledged_at IS NULL
            UNION
            SELECT order_id FROM commerce.return_inspections WHERE inspected_at IS NULL
        ) pending ON pending.order_id=o.id
        WHERE requested_state='follow_up' AND (SELECT allowed FROM owned)
          AND o.store_id=target_store AND o.status='completed' AND (before_id IS NULL OR o.id<before_id)
        ORDER BY o.id DESC LIMIT 21)
    )
    SELECT coalesce(array_agg(page.id ORDER BY page.id DESC),'{}'::bigint[])
    FROM (SELECT id FROM candidates ORDER BY id DESC LIMIT 21) page;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.store_order_page_ids(subject uuid, target_store bigint, requested_state text, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.store_order_page_ids(subject uuid, target_store bigint, requested_state text, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.store_performance(subject uuid, target_store bigint, window_days integer) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION commerce.store_performance(subject uuid, target_store bigint, window_days integer) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.store_performance(subject uuid, target_store bigint, window_days integer) TO scope_runtime;
