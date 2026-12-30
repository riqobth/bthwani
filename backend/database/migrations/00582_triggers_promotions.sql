-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION promotions.guard_quantity_terms() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 RAISE EXCEPTION 'Quantity terms are immutable' USING ERRCODE='55000';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.guard_quantity_terms() FROM PUBLIC;
CREATE TRIGGER immutable_quantity_terms BEFORE UPDATE OR DELETE ON promotions.quantity_coupon_terms
 FOR EACH ROW EXECUTE FUNCTION promotions.guard_quantity_terms();
CREATE TRIGGER immutable_quantity_items BEFORE UPDATE OR DELETE ON promotions.quantity_coupon_items
 FOR EACH ROW EXECUTE FUNCTION promotions.guard_quantity_terms();

-- +goose StatementBegin
CREATE FUNCTION promotions.require_quantity_terms() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF NEW.discount_type='buy_x_get_y' AND NOT EXISTS(SELECT FROM promotions.quantity_coupon_terms t
  WHERE t.coupon_id=NEW.id AND EXISTS(SELECT FROM promotions.quantity_coupon_items i WHERE i.coupon_id=t.coupon_id AND i.qualifies)
   AND EXISTS(SELECT FROM promotions.quantity_coupon_items i WHERE i.coupon_id=t.coupon_id AND i.rewards))
 THEN RAISE EXCEPTION 'Quantity offer requires terms' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.require_quantity_terms() FROM PUBLIC;
CREATE CONSTRAINT TRIGGER require_quantity_terms AFTER INSERT OR UPDATE ON promotions.coupons
 DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION promotions.require_quantity_terms();
