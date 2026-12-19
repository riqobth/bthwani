-- +goose Up
ALTER TABLE promotions.order_redemptions
    ADD COLUMN released_at timestamptz;

-- +goose StatementBegin
CREATE FUNCTION promotions.release_order_coupon(target_order bigint)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    redemption promotions.order_redemptions;
    now_ts timestamptz := clock_timestamp();
BEGIN
    SELECT * INTO redemption
    FROM promotions.order_redemptions
    WHERE order_id = target_order AND released_at IS NULL
    FOR UPDATE;
    IF NOT FOUND THEN
        RETURN false;
    END IF;
    UPDATE promotions.order_redemptions
    SET released_at = now_ts
    WHERE order_id = target_order;
    UPDATE promotions.coupons
    SET redeemed_count = greatest(0, redeemed_count - 1),
        revision = revision + 1,
        updated_at = now_ts
    WHERE id = redemption.coupon_id;
    RETURN true;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.release_order_coupon(bigint) FROM PUBLIC, scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.release_coupon_on_order_close()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
BEGIN
    PERFORM promotions.release_order_coupon(NEW.id);
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.release_coupon_on_order_close() FROM PUBLIC, scope_runtime;

CREATE TRIGGER release_coupon_after_order_close
    AFTER UPDATE OF status ON commerce.orders
    FOR EACH ROW
    WHEN (NEW.status IN ('cancelled', 'rejected') AND OLD.status IS DISTINCT FROM NEW.status)
    EXECUTE FUNCTION commerce.release_coupon_on_order_close();

-- +goose Down
-- Forward recovery preserves coupon redemption history.
