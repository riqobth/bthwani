-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.operator_platform_analytics(window_days integer) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    until_ts timestamptz;
    from_ts timestamptz;
    result jsonb;
BEGIN
    IF window_days IS NULL OR window_days NOT IN (7, 30) THEN
        RAISE EXCEPTION 'unsupported platform analytics window' USING ERRCODE = '22023';
    END IF;
    until_ts := statement_timestamp();
    from_ts := until_ts - make_interval(hours => window_days * 24);
    SELECT jsonb_build_object(
        'days', window_days,
        'from', from_ts,
        'until', until_ts,
        'counts', (
            SELECT jsonb_build_object(
                'pending', count(*) FILTER (WHERE o.status = 'pending'),
                'accepted', count(*) FILTER (WHERE o.status = 'accepted'),
                'ready', count(*) FILTER (WHERE o.status = 'ready'),
                'completed', count(*) FILTER (WHERE o.status = 'completed'),
                'cancelled', count(*) FILTER (WHERE o.status = 'cancelled'),
                'rejected', count(*) FILTER (WHERE o.status = 'rejected')
            )
            FROM commerce.orders o
            WHERE o.created_at >= from_ts AND o.created_at < until_ts
        ),
        'completedSales', (
            SELECT coalesce(jsonb_agg(jsonb_build_object(
                'currency', s.currency,
                'orderCount', s.order_count,
                'totalMinor', s.total_minor
            ) ORDER BY s.currency), '[]'::jsonb)
            FROM (
                SELECT o.currency, count(*)::bigint AS order_count, sum(o.total_minor)::bigint AS total_minor
                FROM commerce.orders o
                WHERE o.status = 'completed'
                  AND o.created_at >= from_ts AND o.created_at < until_ts
                GROUP BY o.currency
            ) s
        ),
        'topStores', (
            SELECT coalesce(jsonb_agg(jsonb_build_object(
                'storeId', t.store_id,
                'storeName', t.store_name,
                'completedOrders', t.completed_orders,
                'currency', t.currency,
                'totalMinor', t.total_minor
            ) ORDER BY t.completed_orders DESC, t.store_id ASC, t.currency ASC), '[]'::jsonb)
            FROM (
                SELECT o.store_id,
                       s.name AS store_name,
                       count(*)::bigint AS completed_orders,
                       o.currency,
                       sum(o.total_minor)::bigint AS total_minor
                FROM commerce.orders o
                JOIN merchants.stores s ON s.id = o.store_id
                WHERE o.status = 'completed'
                  AND o.created_at >= from_ts AND o.created_at < until_ts
                GROUP BY o.store_id, s.name, o.currency
                ORDER BY completed_orders DESC, o.store_id ASC, o.currency ASC
                LIMIT 5
            ) t
        ),
        'demandHeatmap', (
            SELECT coalesce(jsonb_agg(jsonb_build_object(
                'serviceAreaId', h.service_area_id,
                'cityName', h.city_name,
                'areaName', h.area_name,
                'timeSlot', h.time_slot,
                'orderCount', h.order_count,
                'completedOrders', h.completed_orders
            ) ORDER BY h.order_count DESC, h.service_area_id ASC, h.time_slot ASC), '[]'::jsonb)
            FROM (
                SELECT o.delivery_service_area_id AS service_area_id,
                       o.delivery_city_name AS city_name,
                       o.delivery_service_area_name AS area_name,
                       CASE
                           WHEN extract(hour FROM timezone('Asia/Aden', o.created_at)) < 6 THEN 'overnight'
                           WHEN extract(hour FROM timezone('Asia/Aden', o.created_at)) < 12 THEN 'morning'
                           WHEN extract(hour FROM timezone('Asia/Aden', o.created_at)) < 18 THEN 'afternoon'
                           ELSE 'evening'
                       END AS time_slot,
                       count(*)::bigint AS order_count,
                       count(*) FILTER (WHERE o.status = 'completed')::bigint AS completed_orders
                FROM commerce.orders o
                WHERE o.delivery_service_area_id IS NOT NULL
                  AND o.status NOT IN ('cancelled', 'rejected')
                  AND o.created_at >= from_ts AND o.created_at < until_ts
                GROUP BY o.delivery_service_area_id, o.delivery_city_name, o.delivery_service_area_name,
                    CASE
                        WHEN extract(hour FROM timezone('Asia/Aden', o.created_at)) < 6 THEN 'overnight'
                        WHEN extract(hour FROM timezone('Asia/Aden', o.created_at)) < 12 THEN 'morning'
                        WHEN extract(hour FROM timezone('Asia/Aden', o.created_at)) < 18 THEN 'afternoon'
                        ELSE 'evening'
                    END
                ORDER BY order_count DESC, service_area_id ASC, time_slot ASC
                LIMIT 60
            ) h
        ),
        'platform', jsonb_build_object(
            'publishedStores', (SELECT count(*)::bigint FROM merchants.published_stores),
            'pendingStores', (SELECT count(*)::bigint FROM operators.submitted_stores),
            'activeCaptains', (SELECT count(*)::bigint FROM fulfillment.captains WHERE active),
            'openSupportCases', (SELECT count(*)::bigint FROM support.cases WHERE state = 'open'),
            'unsettledOrders', (SELECT count(*)::bigint FROM finance.operator_unsettled_orders)
        )
    ) INTO result;
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.operator_platform_analytics(window_days integer) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.operator_platform_analytics(window_days integer) TO scope_runtime;
