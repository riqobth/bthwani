-- +goose Up
-- Cash is an explicit risk signal for an unqualified Customer. Other risk
-- signals and exceptional review require their own approved policy.
CREATE TABLE commerce.cash_order_confirmations (
    order_id bigint PRIMARY KEY REFERENCES commerce.orders(id),
    confirmed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    required_at_creation boolean NOT NULL
);

ALTER FUNCTION commerce.create_order_with_tender(uuid,bigint,uuid,bigint[],integer[],text,bigint,text,text,text,uuid,bigint,text,text)
    RENAME TO create_order_with_tender_internal;
REVOKE ALL ON FUNCTION commerce.create_order_with_tender_internal(uuid,bigint,uuid,bigint[],integer[],text,bigint,text,text,text,uuid,bigint,text,text) FROM PUBLIC,scope_runtime;

-- All earlier order creation paths are internal to the checked entry point.
-- Their security-definer callers continue to run as the migration owner.
-- +goose StatementBegin
DO $$
DECLARE entry regprocedure;
BEGIN
    FOR entry IN
        SELECT p.oid::regprocedure FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
        WHERE n.nspname='commerce' AND p.proname IN (
            'create_order','create_order_on_stock','create_order_with_coupon',
            'create_order_with_delivery_source','create_order_with_pickup'
        )
    LOOP
        EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC,scope_runtime',entry);
    END LOOP;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.create_order_with_tender(
    subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[],
    handover_method text, service_area_id bigint, delivery_address text, recipient_name text,
    requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, tender text,
    risk_confirmed boolean DEFAULT false
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE qualification jsonb; required boolean := false; existing bigint; result bigint; person bigint;
BEGIN
    IF risk_confirmed IS TRUE AND tender IS DISTINCT FROM 'cash' THEN RETURN -2; END IF;
    -- Match guard_checkout_attempt and create_order_on_stock lock ordering.
    -- The Person lock serializes qualification and creation for this Customer.
    SELECT l.person_id INTO person FROM identity.identity_links l
    JOIN identity.people p ON p.id=l.person_id
    WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RETURN -4; END IF;
    existing := commerce.customer_order_request(subject,request_key);
    IF existing=0 AND tender='cash' THEN
        qualification := commerce.customer_order_qualification(subject);
        IF qualification IS NULL THEN RETURN -4; END IF;
        required := (qualification->>'verifiedSuccessfulOrderCount')::integer < 3;
        IF required AND risk_confirmed IS NOT TRUE THEN RETURN -5; END IF;
    END IF;
    result := commerce.create_order_with_tender_internal(subject,target_store,request_key,item_ids,quantities,
        handover_method,service_area_id,delivery_address,recipient_name,requested_source,pickup_branch,
        pickup_revision,coupon_code,tender);
    IF result>0 AND existing=0 AND tender='cash' AND risk_confirmed IS TRUE THEN
        INSERT INTO commerce.cash_order_confirmations(order_id,required_at_creation) VALUES(result,required)
        ON CONFLICT DO NOTHING;
    END IF;
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_order_with_tender(uuid,bigint,uuid,bigint[],integer[],text,bigint,text,text,text,uuid,bigint,text,text,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION commerce.create_order_with_tender(uuid,bigint,uuid,bigint[],integer[],text,bigint,text,text,text,uuid,bigint,text,text,boolean) TO scope_runtime;

-- +goose Down
-- Preserve recorded confirmations during forward recovery.
