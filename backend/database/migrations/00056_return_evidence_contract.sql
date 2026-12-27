-- +goose Up

-- Commerce owns the physical receipt, order terms and inspection pagination.
-- These private functions are consumed by the authorized Finance evidence operation.
-- +goose StatementBegin
CREATE FUNCTION commerce.return_inspection_evidence(target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    SET "TimeZone" TO 'UTC'
    AS $$
    SELECT jsonb_build_object('detail',jsonb_build_object(
        'orderId',o.id,'storeId',o.store_id,'itemId',p.item_id,'title',i.title,'unit',i.unit,
        'soldQuantity',i.quantity,'returnedQuantity',p.quantity,'condition',p.condition,'inspectedAt',p.inspected_at,
        'reason',r.reason,'currency',o.currency,'orderTotalMinor',o.total_minor,'lineTotalMinor',i.line_total_minor))
      || CASE WHEN m.item_id IS NULL THEN '{}'::jsonb ELSE
        jsonb_build_object('measured',commerce.measured_quantity_projection(p.order_id,p.item_id),
          'measuredReceipt',jsonb_build_object('kind',receipt.kind,'receivedBase',receipt.received_base)) END
    FROM commerce.return_inspections p
    JOIN commerce.orders o ON o.id=p.order_id
    JOIN commerce.order_items i ON i.order_id=p.order_id AND i.item_id=p.item_id
    JOIN commerce.after_delivery_reviews r ON r.order_id=p.order_id
    LEFT JOIN commerce.order_measured_quantities m ON m.order_id=p.order_id AND m.item_id=p.item_id
    LEFT JOIN commerce.measured_return_receipts receipt ON receipt.order_id=m.order_id AND receipt.item_id=m.item_id
    WHERE p.order_id=target_order AND p.item_id=target_item AND p.inspected_at IS NOT NULL
      AND (m.item_id IS NULL OR (receipt.kind,receipt.received_base)=(m.kind,m.requested_base));
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.return_inspection_cursor(target_order bigint, target_item bigint) RETURNS timestamptz
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT inspected_at FROM commerce.return_inspections
    WHERE order_id=target_order AND item_id=target_item AND inspected_at IS NOT NULL;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.return_inspections_before(cutoff timestamptz, before_order bigint, before_item bigint)
RETURNS TABLE(order_id bigint, item_id bigint, inspected_at timestamptz)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT p.order_id,p.item_id,p.inspected_at FROM commerce.return_inspections p
    WHERE p.inspected_at IS NOT NULL AND (cutoff IS NULL OR
      (p.inspected_at,p.order_id,p.item_id)<(cutoff,before_order,before_item))
    ORDER BY p.inspected_at DESC,p.order_id DESC,p.item_id DESC LIMIT 21;
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION commerce.return_inspection_evidence(bigint,bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION commerce.return_inspection_cursor(bigint,bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION commerce.return_inspections_before(timestamptz,bigint,bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.return_evidence_snapshot(target_order bigint, target_item bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    physical jsonb;
    detail jsonb;
    total bigint;
    currency text;
    h finance.journal_entries%ROWTYPE;
    x finance.journal_entries%ROWTYPE;
    s finance.journal_entries%ROWTYPE;
BEGIN
    physical:=commerce.return_inspection_evidence(target_order,target_item);
    IF physical IS NULL THEN RETURN NULL; END IF;
    detail:=physical->'detail';
    total:=(detail->>'orderTotalMinor')::bigint;
    currency:=detail->>'currency';
    SELECT * INTO h FROM finance.journal_entries WHERE idempotency_key='order_hold:'||target_order::text;
    SELECT * INTO x FROM finance.journal_entries WHERE idempotency_key='order_release:'||target_order::text;
    SELECT * INTO s FROM finance.journal_entries WHERE idempotency_key='order_settle:'||target_order::text;
    detail:=detail||jsonb_build_object(
      'paymentState',CASE
        WHEN h.id IS NOT NULL AND (h.reference_type<>'order_hold' OR h.reference_id<>target_order OR h.currency<>currency OR h.amount_minor<>total)
          OR x.id IS NOT NULL AND (x.reference_type<>'order_release' OR x.reference_id<>target_order OR x.currency<>currency OR x.amount_minor<>total)
          OR s.id IS NOT NULL AND (s.reference_type<>'order_settle' OR s.reference_id<>target_order OR s.currency<>currency OR s.amount_minor<>total)
          OR x.id IS NOT NULL AND s.id IS NOT NULL
          OR h.id IS NULL AND (x.id IS NOT NULL OR s.id IS NOT NULL)
          OR total=0 AND h.id IS NOT NULL THEN 'evidence_conflict'
        WHEN total=0 THEN 'not_required'
        WHEN x.id IS NOT NULL THEN 'released'
        WHEN s.id IS NOT NULL THEN 'settled'
        WHEN h.id IS NOT NULL THEN 'held'
        ELSE 'no_evidence' END,
      'holdEntryId',CASE WHEN h.reference_type='order_hold' AND h.reference_id=target_order THEN h.id END,
      'releaseEntryId',CASE WHEN x.reference_type='order_release' AND x.reference_id=target_order THEN x.id END,
      'settlementEntryId',CASE WHEN s.reference_type='order_settle' AND s.reference_id=target_order THEN s.id END);
    RETURN jsonb_build_object('detail',detail,
      'hold',jsonb_build_array(h.id,h.reference_type,h.reference_id,h.currency,h.amount_minor),
      'release',jsonb_build_array(x.id,x.reference_type,x.reference_id,x.currency,x.amount_minor),
      'settlement',jsonb_build_array(s.id,s.reference_type,s.reference_id,s.currency,s.amount_minor))
      ||coalesce(finance.return_captured_coupon_snapshot(target_order)-'projection','{}'::jsonb)
      ||(physical-'detail');
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION finance.read_return_payment_evidence_page(
    subject uuid, before_order bigint, before_item bigint, include_attestation boolean) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE cutoff timestamptz;
BEGIN
    IF NOT EXISTS (SELECT FROM identity.identity_links l
        JOIN operators.operators op ON op.person_id=l.person_id AND op.state='active'
        WHERE l.provider_subject=subject) THEN RETURN '403'::jsonb; END IF;
    IF (before_order IS NULL)<>(before_item IS NULL) THEN RETURN '400'::jsonb; END IF;
    IF before_order IS NOT NULL THEN
        cutoff:=commerce.return_inspection_cursor(before_order,before_item);
        IF cutoff IS NULL THEN RETURN '404'::jsonb; END IF;
    END IF;
    RETURN (
        WITH selected AS MATERIALIZED (
            SELECT * FROM commerce.return_inspections_before(cutoff,before_order,before_item)
        ), page AS (
            SELECT * FROM selected ORDER BY inspected_at DESC,order_id DESC,item_id DESC LIMIT 20
        ), snapshots AS MATERIALIZED (
            SELECT p.order_id,p.item_id,p.inspected_at,finance.return_evidence_snapshot(p.order_id,p.item_id) AS snapshot
            FROM page p
        ), evidence AS (
            SELECT e.order_id,e.item_id,e.inspected_at,(e.snapshot->'detail')
              ||CASE WHEN e.snapshot ? 'measured' THEN jsonb_build_object('measuredQuantity',e.snapshot->'measured') ELSE '{}'::jsonb END
              ||CASE WHEN include_attestation THEN jsonb_build_object('attestation',
                  finance.return_evidence_attestation(e.order_id,e.item_id,finance.return_evidence_version(e.snapshot)))
                ELSE '{}'::jsonb END AS detail
            FROM snapshots e
        )
        SELECT jsonb_build_object('items',coalesce(jsonb_agg(detail ORDER BY inspected_at DESC,order_id DESC,item_id DESC),'[]'::jsonb),
          'more',(SELECT count(*)>20 FROM selected)) FROM evidence
    );
END;
$$;
-- +goose StatementEnd

DROP FUNCTION finance.return_evidence_snapshot_legacy(bigint,bigint);
