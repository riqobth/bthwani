-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION commerce.store_order_attention(subject uuid,target_store bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog SET timezone='UTC' AS $$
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
REVOKE ALL ON FUNCTION commerce.store_order_attention(uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION commerce.store_order_attention(uuid,bigint) TO scope_runtime;
