-- +goose Up
-- A bounded, redacted view of Commerce facts. These records do not establish fault.
-- +goose StatementBegin
CREATE FUNCTION commerce.support_review_facts(target_order bigint, target_item bigint) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' SET "TimeZone" TO 'UTC' AS $$
 SELECT jsonb_build_object(
  'order',jsonb_build_object('id',o.id,'storeId',o.store_id,'status',o.status,
    'method',o.handover_method,'source',o.delivery_source,'revision',o.revision),
  'report',(SELECT jsonb_build_object('reason',r.reason,'submittedAt',r.submitted_at,
    'acknowledgedAt',r.acknowledged_at) FROM commerce.after_delivery_reviews r WHERE r.order_id=o.id),
  'returns',coalesce((SELECT jsonb_agg(jsonb_build_object('itemId',p.item_id,'quantity',p.quantity,
    'receivedAt',p.received_at,'receivedBy',p.received_by,'condition',p.condition,
    'inspectedAt',p.inspected_at,'inspectedBy',p.inspected_by) ORDER BY p.item_id)
    FROM (SELECT * FROM commerce.return_inspections WHERE order_id=o.id
      AND (target_item IS NULL OR item_id=target_item) ORDER BY item_id LIMIT 50) p),'[]'::jsonb),
  'returnsTruncated',(SELECT count(*)>50 FROM commerce.return_inspections WHERE order_id=o.id
      AND (target_item IS NULL OR item_id=target_item)))
 FROM commerce.orders o WHERE o.id=target_order;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.support_review_facts(target_order bigint, target_item bigint) FROM PUBLIC;
