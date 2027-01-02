-- +goose Up
-- Automatically consume the store's `monthly_orders` subscription feature entitlement
-- whenever a new order is inserted into commerce.orders.
-- Stores without an active subscription or without a configured `monthly_orders` feature
-- pass through untouched (`enforced = false, allowed = true`).

-- +goose StatementBegin
CREATE FUNCTION commerce.enforce_order_subscription_entitlement() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
    outcome jsonb;
BEGIN
    outcome := finance.consume_subscription_feature_entitlement(NEW.store_id, 'monthly_orders', 1);
    IF outcome = '400'::jsonb THEN
        RAISE EXCEPTION 'Invalid order entitlement check' USING ERRCODE = '22023';
    END IF;
    IF coalesce((outcome->>'allowed')::boolean, false) IS NOT TRUE THEN
        RAISE EXCEPTION 'Order feature entitlement rejected: %', coalesce(outcome->>'reason', 'denied')
            USING ERRCODE = 'P0001';
    END IF;
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.enforce_order_subscription_entitlement() FROM PUBLIC;

CREATE TRIGGER trg_orders_consume_monthly_entitlement
    AFTER INSERT ON commerce.orders
    FOR EACH ROW
    EXECUTE FUNCTION commerce.enforce_order_subscription_entitlement();

-- +goose Down
DROP TRIGGER IF EXISTS trg_orders_consume_monthly_entitlement ON commerce.orders;
DROP FUNCTION IF EXISTS commerce.enforce_order_subscription_entitlement();
