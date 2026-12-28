-- name: StoreStockPriorities :one
WITH performance AS MATERIALIZED (
 SELECT commerce.store_performance(sqlc.arg(subject)::uuid,sqlc.arg(store_id)::bigint,
                                   sqlc.arg(window_days)::integer) AS data
)
SELECT jsonb_build_object('performance',p.data,'stock',coalesce((
 SELECT jsonb_agg(jsonb_build_object('id',i.id,'title',i.title,'unit',i.unit,
                                    'stockQty',i.stock_qty,'available',i.available) ORDER BY i.id)
 FROM catalog.owner_items i
 WHERE i.provider_subject=sqlc.arg(subject)::uuid AND i.store_id=sqlc.arg(store_id)::bigint
   AND i.id IN (SELECT (t->>'itemId')::bigint FROM jsonb_array_elements(p.data->'topItems') t)
),'[]'::jsonb))::jsonb AS result FROM performance p;
