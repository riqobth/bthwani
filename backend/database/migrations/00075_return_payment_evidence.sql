-- +goose Up
CREATE INDEX return_inspections_review_order ON commerce.return_inspections
    (inspected_at DESC,order_id DESC,item_id DESC) WHERE inspected_at IS NOT NULL;

-- +goose StatementBegin
CREATE FUNCTION finance.read_return_payment_evidence(subject uuid,before_order bigint,before_item bigint)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE cutoff timestamptz;
BEGIN
    IF NOT EXISTS (SELECT FROM identity.identity_links l
        JOIN operators.operators op ON op.person_id=l.person_id AND op.state='active'
        WHERE l.provider_subject=subject) THEN RETURN '403'::jsonb; END IF;
    IF (before_order IS NULL)<>(before_item IS NULL) THEN RETURN '400'::jsonb; END IF;
    IF before_order IS NOT NULL THEN
        SELECT inspected_at INTO cutoff FROM commerce.return_inspections
        WHERE order_id=before_order AND item_id=before_item AND inspected_at IS NOT NULL;
        IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
    END IF;

    RETURN (
        WITH selected AS MATERIALIZED (
            SELECT r.order_id,r.item_id,r.quantity,r.condition,r.inspected_at
            FROM commerce.return_inspections r
            WHERE r.inspected_at IS NOT NULL AND (cutoff IS NULL OR
                (r.inspected_at,r.order_id,r.item_id)<(cutoff,before_order,before_item))
            ORDER BY r.inspected_at DESC,r.order_id DESC,r.item_id DESC LIMIT 21
        ),
        page AS (
            SELECT * FROM selected ORDER BY inspected_at DESC,order_id DESC,item_id DESC LIMIT 20
        ),
        evidence AS (
            SELECT p.order_id,p.item_id,p.inspected_at,
              jsonb_build_object(
              'orderId',o.id,'storeId',o.store_id,'itemId',p.item_id,'title',i.title,'unit',i.unit,
              'soldQuantity',i.quantity,'returnedQuantity',p.quantity,'condition',p.condition,'inspectedAt',p.inspected_at,
              'reason',r.reason,'currency',o.currency,'orderTotalMinor',o.total_minor,'lineTotalMinor',i.line_total_minor,
              'paymentState',CASE
                WHEN h.id IS NOT NULL AND (h.reference_type<>'order_hold' OR h.reference_id<>o.id OR h.currency<>o.currency OR h.amount_minor<>o.total_minor)
                  OR x.id IS NOT NULL AND (x.reference_type<>'order_release' OR x.reference_id<>o.id OR x.currency<>o.currency OR x.amount_minor<>o.total_minor)
                  OR s.id IS NOT NULL AND (s.reference_type<>'order_settle' OR s.reference_id<>o.id OR s.currency<>o.currency OR s.amount_minor<>o.total_minor)
                  OR x.id IS NOT NULL AND s.id IS NOT NULL
                  OR h.id IS NULL AND (x.id IS NOT NULL OR s.id IS NOT NULL)
                  OR o.total_minor=0 AND h.id IS NOT NULL THEN 'evidence_conflict'
                WHEN o.total_minor=0 THEN 'not_required'
                WHEN x.id IS NOT NULL THEN 'released'
                WHEN s.id IS NOT NULL THEN 'settled'
                WHEN h.id IS NOT NULL THEN 'held'
                ELSE 'no_evidence' END,
              'holdEntryId',CASE WHEN h.reference_type='order_hold' AND h.reference_id=o.id THEN h.id END,
              'releaseEntryId',CASE WHEN x.reference_type='order_release' AND x.reference_id=o.id THEN x.id END,
              'settlementEntryId',CASE WHEN s.reference_type='order_settle' AND s.reference_id=o.id THEN s.id END) AS detail
            FROM page p
            JOIN commerce.orders o ON o.id=p.order_id
            JOIN commerce.order_items i ON i.order_id=p.order_id AND i.item_id=p.item_id
            JOIN commerce.after_delivery_reviews r ON r.order_id=p.order_id
            LEFT JOIN finance.journal_entries h ON h.idempotency_key='order_hold:' || p.order_id::text
            LEFT JOIN finance.journal_entries x ON x.idempotency_key='order_release:' || p.order_id::text
            LEFT JOIN finance.journal_entries s ON s.idempotency_key='order_settle:' || p.order_id::text
        )
        SELECT jsonb_build_object('items',coalesce(jsonb_agg(detail ORDER BY inspected_at DESC,order_id DESC,item_id DESC),'[]'::jsonb),
          'more',(SELECT count(*)>20 FROM selected)) FROM evidence
    );
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.read_return_payment_evidence(uuid,bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.read_return_payment_evidence(uuid,bigint,bigint) TO scope_runtime;
