-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.confirm_draft_order(subject uuid, p_token uuid, p_request_key uuid, p_handover_method text DEFAULT 'pickup', p_service_area_id bigint DEFAULT NULL, p_delivery_address text DEFAULT NULL, p_recipient_name text DEFAULT NULL, p_delivery_source text DEFAULT NULL) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    actor bigint;
    d commerce.draft_orders%ROWTYPE;
    v_item_ids bigint[];
    v_quantities integer[];
    v_order_id bigint;
BEGIN
    IF p_token IS NULL OR p_token = '00000000-0000-0000-0000-000000000000'::uuid
       OR p_request_key IS NULL OR p_request_key = '00000000-0000-0000-0000-000000000000'::uuid THEN
        RETURN '400'::jsonb;
    END IF;

    SELECT l.person_id INTO actor FROM identity.identity_links l WHERE l.provider_subject = subject FOR SHARE OF l;
    IF NOT FOUND THEN RETURN '403'::jsonb; END IF;

    SELECT * INTO d FROM commerce.draft_orders WHERE review_token = p_token FOR UPDATE;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    IF d.status = 'converted' AND d.converted_by = actor AND d.converted_request_id = p_request_key THEN
        IF NOT EXISTS (
            SELECT FROM commerce.orders o WHERE o.id = d.converted_order_id
              AND o.handover_method IS NOT DISTINCT FROM p_handover_method
              AND o.delivery_service_area_id IS NOT DISTINCT FROM p_service_area_id
              AND o.delivery_address IS NOT DISTINCT FROM p_delivery_address
              AND o.recipient_name IS NOT DISTINCT FROM p_recipient_name
              AND o.delivery_source IS NOT DISTINCT FROM CASE
                  WHEN p_handover_method = 'delivery' THEN coalesce(p_delivery_source, 'store')
                  ELSE NULL END
        ) THEN RETURN '409'::jsonb; END IF;
        RETURN jsonb_build_object(
            'draftOrderId', d.id,
            'orderId', d.converted_order_id,
            'status', 'converted'
        );
    END IF;
    IF d.status <> 'open' OR d.expires_at <= clock_timestamp() THEN
        RETURN '409'::jsonb;
    END IF;

    SELECT array_agg(di.item_id ORDER BY di.item_id), array_agg(di.quantity ORDER BY di.item_id)
    INTO v_item_ids, v_quantities
    FROM commerce.draft_order_items di
    WHERE di.draft_order_id = d.id;

    -- The canonical checkout locks and prices the current items. Roll back its
    -- writes if that snapshot differs from the prices the customer reviewed.
    BEGIN
        -- The supplied reference belongs to this draft's replay record.
        -- Ordinary checkout uses a separate, globally scoped order reference.
        v_order_id := commerce.create_order_with_tender(
            subject, d.store_id, gen_random_uuid(), v_item_ids, v_quantities,
            p_handover_method, p_service_area_id, p_delivery_address, p_recipient_name,
            p_delivery_source, NULL, NULL, NULL, 'wallet', false
        );
        IF v_order_id > 0 AND (
            NOT EXISTS (SELECT FROM commerce.orders o WHERE o.id = v_order_id AND o.currency = d.currency)
            OR EXISTS (
                SELECT FROM commerce.draft_order_items di
                WHERE di.draft_order_id = d.id AND NOT EXISTS (
                    SELECT FROM commerce.order_items oi
                    WHERE oi.order_id = v_order_id AND oi.item_id = di.item_id
                      AND oi.quantity = di.quantity AND oi.unit_price_minor = di.unit_price_minor
                )
            )
            OR (SELECT count(*) FROM commerce.order_items WHERE order_id = v_order_id)
               <> (SELECT count(*) FROM commerce.draft_order_items WHERE draft_order_id = d.id)
        ) THEN
            RAISE EXCEPTION USING ERRCODE = 'BTH01', MESSAGE = 'Draft prices changed';
        END IF;
    EXCEPTION WHEN SQLSTATE 'BTH01' THEN
        RETURN '409'::jsonb;
    END;
    IF v_order_id = 0 THEN RETURN '403'::jsonb; END IF;
    IF v_order_id IS NULL OR v_order_id < 0 THEN RETURN '409'::jsonb; END IF;

    UPDATE commerce.draft_orders
    SET status = 'converted',
        converted_order_id = v_order_id,
        converted_by = actor,
        converted_request_id = p_request_key,
        converted_at = clock_timestamp(),
        revision = d.revision + 1
    WHERE id = d.id;

    RETURN jsonb_build_object(
        'draftOrderId', d.id,
        'orderId', v_order_id,
        'status', 'converted'
    );
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.confirm_draft_order(subject uuid, p_token uuid, p_request_key uuid, p_handover_method text, p_service_area_id bigint, p_delivery_address text, p_recipient_name text, p_delivery_source text) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.confirm_draft_order(subject uuid, p_token uuid, p_request_key uuid, p_handover_method text, p_service_area_id bigint, p_delivery_address text, p_recipient_name text, p_delivery_source text) TO scope_runtime;
