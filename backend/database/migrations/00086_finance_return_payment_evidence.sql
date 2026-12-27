-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION finance.read_return_payment_evidence_page(subject uuid, before_order bigint, before_item bigint, include_attestation boolean) RETURNS jsonb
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
REVOKE ALL ON FUNCTION finance.read_return_payment_evidence_page(subject uuid, before_order bigint, before_item bigint, include_attestation boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.read_return_payment_evidence_page(subject uuid, before_order bigint, before_item bigint, include_attestation boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION finance.read_return_payment_evidence_with_coupons(subject uuid, before_order bigint, before_item bigint, include_attestation boolean) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE page jsonb; detail jsonb; coupon jsonb; items jsonb:='[]'::jsonb;
BEGIN
    page:=finance.read_return_payment_evidence_page(subject,before_order,before_item,include_attestation);
    IF jsonb_typeof(page) IS DISTINCT FROM 'object' THEN RETURN page; END IF;
    FOR detail IN SELECT value FROM jsonb_array_elements(page->'items') LOOP
        coupon:=finance.return_captured_coupon_snapshot((detail->>'orderId')::bigint);
        IF coupon IS NOT NULL THEN
            detail:=detail||jsonb_build_object('coupon',coupon->'projection');
        END IF;
        items:=items||jsonb_build_array(detail);
    END LOOP;
    RETURN jsonb_build_object('items',items,'more',page->'more','couponEvidenceIncluded',true);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.read_return_payment_evidence_with_coupons(subject uuid, before_order bigint, before_item bigint, include_attestation boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION finance.read_return_payment_evidence_with_coupons(subject uuid, before_order bigint, before_item bigint, include_attestation boolean) TO scope_runtime;
