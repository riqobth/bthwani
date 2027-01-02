-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.create_order_with_tender_internal(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, tender text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result bigint; mode text; existing boolean;
BEGIN
    IF tender IS NULL OR tender NOT IN ('','wallet','cash') THEN RETURN -2; END IF;
    -- The wrapped order, stock and coupon writes roll back together on mismatch.
    existing := commerce.customer_order_request(subject,request_key)>0;
    result := commerce.create_order_with_coupon(subject,target_store,request_key,item_ids,quantities,
        handover_method,service_area_id,delivery_address,recipient_name,requested_source,
        pickup_branch,pickup_revision,coupon_code);
    IF result<=0 THEN RETURN result; END IF;
    -- A coupon can reduce the captured total to zero after the initial stock
    -- calculation. Roll back the order, reservation and redemption together.
    IF handover_method='delivery' AND EXISTS (
        SELECT FROM commerce.orders WHERE id=result AND total_minor=0
    ) THEN RAISE EXCEPTION 'Delivery requires a positive payable total' USING ERRCODE='BT002'; END IF;
    SELECT coalesce(v.payment_mode,'wallet') INTO mode FROM finance.order_commission_terms t
    LEFT JOIN finance.store_agreement_versions v ON v.id=t.agreement_version_id WHERE t.order_id=result;
    -- Store cash collection is restricted to pickup. It must never enter
    -- the platform Captain custody and settlement path.
    IF EXISTS (
      SELECT FROM finance.order_commission_terms t
      JOIN finance.store_agreement_versions v ON v.id=t.agreement_version_id
      JOIN commerce.orders o ON o.id=t.order_id
      WHERE t.order_id=result AND v.collector='store'
        AND (tender IS DISTINCT FROM 'cash' OR o.handover_method IS DISTINCT FROM 'pickup')
    ) THEN RAISE EXCEPTION 'Store collection requires pickup cash' USING ERRCODE='BT002'; END IF;
    -- An omitted choice is valid only when the captured terms offer one mode.
    -- Check after capturing terms so a concurrent agreement change cannot select
    -- a payment method on the Customer's behalf.
    IF tender='' THEN
        IF mode='choice' AND EXISTS (SELECT FROM commerce.orders WHERE id=result AND total_minor>0)
        THEN RAISE EXCEPTION 'Payment choice required' USING ERRCODE='BT002'; END IF;
        tender:='wallet';
    END IF;
    IF mode IS NULL OR (NOT finance.agreement_allows_tender(mode,tender) AND NOT (
        tender='wallet' AND EXISTS (SELECT FROM commerce.orders WHERE id=result AND total_minor=0)
    )) THEN
        RAISE EXCEPTION 'Tender does not match captured terms' USING ERRCODE='BT002';
    END IF;
    IF tender='cash' THEN
        IF NOT EXISTS (SELECT FROM commerce.orders o
          JOIN finance.order_commission_terms t ON t.order_id=o.id
          JOIN finance.store_agreement_versions v ON v.id=t.agreement_version_id
          WHERE o.id=result AND o.total_minor>0 AND
            ((o.handover_method='delivery' AND o.delivery_source='bthwani' AND v.collector='platform')
             OR (o.handover_method='pickup' AND v.collector='store' AND v.payment_mode='cash')))
        THEN RAISE EXCEPTION 'Cash collector does not match handover' USING ERRCODE='BT002'; END IF;
        IF existing AND NOT EXISTS (SELECT FROM finance.order_tenders s WHERE s.order_id=result AND s.mode='cash') THEN
            RAISE EXCEPTION 'Missing original cash selection' USING ERRCODE='BT002';
        END IF;
        IF NOT existing THEN PERFORM finance.record_order_tender(result,'cash',NULL,NULL,NULL); END IF;
    ELSIF EXISTS (SELECT FROM finance.order_tenders WHERE order_id=result) THEN
        RAISE EXCEPTION 'Conflicting tender' USING ERRCODE='BT002';
    END IF;
    RETURN result;
EXCEPTION WHEN SQLSTATE 'BT002' THEN RETURN -1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_order_with_tender_internal(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, tender text) FROM PUBLIC;
