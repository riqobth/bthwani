-- +goose Up
-- Advisory public availability. Order creation captures and revalidates terms.
-- +goose StatementBegin
CREATE FUNCTION finance.customer_checkout_cash_available(target_store bigint, curr text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT CASE WHEN NOT EXISTS (SELECT FROM merchants.direct_stores WHERE id=target_store)
      THEN NULL ELSE EXISTS (
        SELECT FROM finance.agreement_activations a
        JOIN finance.store_agreement_versions v ON v.id=a.version_id
        WHERE a.store_id=target_store AND a.currency=curr
          AND a.effective @> statement_timestamp()
          AND v.scope='synthetic_preview' AND v.payment_mode='cash'
      ) END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION finance.customer_checkout_cash_available(bigint,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION finance.customer_checkout_cash_available(bigint,text) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.create_order_with_tender(
    subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[],
    handover_method text, service_area_id bigint, delivery_address text, recipient_name text,
    requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, tender text
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result bigint; mode text; existing boolean;
BEGIN
    IF tender IS NULL OR tender NOT IN ('wallet','cash') THEN RETURN -2; END IF;
    -- The wrapped order, stock and coupon writes roll back together on mismatch.
    existing := commerce.customer_order_request(subject,request_key)>0;
    result := commerce.create_order_with_coupon(subject,target_store,request_key,item_ids,quantities,
        handover_method,service_area_id,delivery_address,recipient_name,requested_source,
        pickup_branch,pickup_revision,coupon_code);
    IF result<=0 THEN RETURN result; END IF;
    SELECT coalesce(v.payment_mode,'wallet') INTO mode FROM finance.order_commission_terms t
    LEFT JOIN finance.store_agreement_versions v ON v.id=t.agreement_version_id WHERE t.order_id=result;
    IF mode IS NULL OR (mode<>tender AND NOT (
        tender='wallet' AND EXISTS (SELECT FROM commerce.orders WHERE id=result AND total_minor=0)
    )) THEN
        RAISE EXCEPTION 'Tender does not match captured terms' USING ERRCODE='BT002';
    END IF;
    IF tender='cash' THEN
        IF NOT EXISTS (SELECT FROM commerce.orders o WHERE o.id=result AND o.delivery_source='bthwani'
                       AND o.handover_method='delivery' AND o.total_minor>0) THEN
            RAISE EXCEPTION 'Cash requires platform delivery' USING ERRCODE='BT002';
        END IF;
        IF existing AND NOT EXISTS (SELECT FROM finance.order_tenders s WHERE s.order_id=result AND s.mode='cash') THEN
            RAISE EXCEPTION 'Missing original cash selection' USING ERRCODE='BT002';
        END IF;
        INSERT INTO finance.order_tenders VALUES(result,'cash') ON CONFLICT DO NOTHING;
    ELSIF EXISTS (SELECT FROM finance.order_tenders WHERE order_id=result) THEN
        RAISE EXCEPTION 'Conflicting tender' USING ERRCODE='BT002';
    END IF;
    RETURN result;
EXCEPTION WHEN SQLSTATE 'BT002' THEN RETURN -1;
END;
$$;
-- +goose StatementEnd

CREATE OR REPLACE VIEW commerce.customer_orders AS
    SELECT l.provider_subject, o.id, o.store_id, o.status, o.currency, o.total_minor, o.revision,
           coalesce(d.stage,'')::text AS delivery_status,
           CASE
             WHEN o.total_minor = 0 THEN 'not_required'
             WHEN EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key = 'order_release:' || o.id::text) THEN 'released'
             WHEN EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key = 'order_settle:' || o.id::text) THEN 'settled'
             WHEN EXISTS (SELECT FROM finance.cod_custody WHERE order_id=o.id AND status='handed_over') THEN 'cash_handed_over'
             WHEN EXISTS (SELECT FROM finance.cod_custody WHERE order_id=o.id AND status='collected') THEN 'cash_collected'
             WHEN EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || o.id::text) THEN 'held'
             WHEN o.status IN ('pending','accepted','ready','completed') AND EXISTS (
                 SELECT FROM finance.order_tenders WHERE order_id=o.id AND mode='cash'
             ) THEN 'cash_due'
             ELSE 'unpaid'
           END AS payment_status,
           o.handover_method, o.delivery_service_area_id, o.delivery_city_name,
           o.delivery_service_area_name, o.delivery_address, o.recipient_name,
           o.delivery_source, pl.location AS pickup_location,
           CASE WHEN r.order_id IS NOT NULL THEN jsonb_build_object(
               'orderId',r.order_id,'reason',r.reason,'submittedAt',r.submitted_at,'acknowledgedAt',r.acknowledged_at) END AS after_delivery_review,
           (SELECT jsonb_agg(x.detail ORDER BY x.item_id) FROM commerce.return_inspection_projection x
            WHERE x.order_id=o.id) AS returned_items
    FROM commerce.orders o
    JOIN identity.identity_links l ON l.person_id = o.customer_person_id
    LEFT JOIN fulfillment.delivery_progress d ON d.order_id = o.id
    LEFT JOIN commerce.order_pickup_locations pl ON pl.order_id=o.id
    LEFT JOIN commerce.after_delivery_reviews r ON r.order_id=o.id;

-- +goose Down
-- Preserve recorded tender and payment evidence during forward recovery.
