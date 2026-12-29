-- +goose Up
-- Removed lines remain checkout evidence and cannot enter the return workflow.

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.record_return_inspection_evidence(subject uuid, target_store bigint, target_order bigint, target_item bigint, action text, units integer, observed_condition text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; sold_units integer; report commerce.after_delivery_reviews%ROWTYPE;
    intake commerce.return_inspections%ROWTYPE;
BEGIN
    IF action='receive' THEN
        IF units IS NULL OR units NOT BETWEEN 1 AND 10000 OR observed_condition IS NOT NULL
        THEN RETURN '400'::jsonb; END IF;
    ELSIF action='inspect' THEN
        IF units IS NOT NULL OR observed_condition IS NULL
          OR observed_condition NOT IN ('damaged','different_item','apparently_intact','inconclusive')
        THEN RETURN '400'::jsonb; END IF;
    ELSE RETURN '400'::jsonb;
    END IF;

    SELECT m.person_id,oi.quantity INTO actor,sold_units
    FROM commerce.orders o
    JOIN commerce.order_items oi ON oi.order_id=o.id AND oi.item_id=target_item
    JOIN merchants.store_owners so ON so.store_id=o.store_id
    JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id
    JOIN identity.store_access_grants g ON g.store_id=o.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
    WHERE o.id=target_order AND o.store_id=target_store AND o.status='completed' AND l.provider_subject=subject
      AND EXISTS(SELECT FROM commerce.effective_order_items e WHERE e.order_id=o.id AND e.item_id=oi.item_id)
    FOR SHARE OF o,oi,so,m,l,g;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    SELECT * INTO report FROM commerce.after_delivery_reviews WHERE order_id=target_order FOR SHARE;
    IF NOT FOUND OR report.acknowledged_at IS NULL OR report.reason='missing_item' THEN RETURN '409'::jsonb; END IF;

    IF action='receive' THEN
        IF units>sold_units THEN RETURN '409'::jsonb; END IF;
        INSERT INTO commerce.return_inspections(order_id,item_id,quantity,received_by,received_at)
        VALUES(target_order,target_item,units,actor,greatest(clock_timestamp(),report.acknowledged_at))
        ON CONFLICT (order_id,item_id) DO NOTHING;
    END IF;
    SELECT * INTO intake FROM commerce.return_inspections
    WHERE order_id=target_order AND item_id=target_item FOR UPDATE;
    IF NOT FOUND THEN RETURN '409'::jsonb; END IF;

    IF action='receive' THEN
        IF intake.quantity<>units THEN RETURN '409'::jsonb; END IF;
    ELSIF intake.condition IS NULL THEN
        UPDATE commerce.return_inspections
        SET condition=observed_condition,inspected_at=greatest(clock_timestamp(),intake.received_at),inspected_by=actor
        WHERE order_id=target_order AND item_id=target_item;
    ELSIF intake.condition<>observed_condition THEN RETURN '409'::jsonb;
    END IF;
    RETURN (SELECT detail FROM commerce.return_inspection_projection WHERE order_id=target_order AND item_id=target_item);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.record_return_inspection_evidence(subject uuid, target_store bigint, target_order bigint, target_item bigint, action text, units integer, observed_condition text) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.return_inspection_evidence(target_order bigint, target_item bigint) RETURNS jsonb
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
      AND EXISTS(SELECT FROM commerce.effective_order_items e WHERE e.order_id=o.id AND e.item_id=i.item_id)
      AND (m.item_id IS NULL OR (receipt.kind,receipt.received_base)=(m.kind,m.requested_base));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.return_inspection_evidence(target_order bigint, target_item bigint) FROM PUBLIC;
