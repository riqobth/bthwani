-- +goose Up
CREATE TRIGGER guard_bound_coupon_redemption BEFORE INSERT ON promotions.order_redemptions
 FOR EACH ROW EXECUTE FUNCTION promotions.guard_bound_coupon_redemption();
CREATE TRIGGER guard_private_coupon_campaign BEFORE INSERT OR UPDATE OF coupon_id,store_id ON promotions.campaigns
 FOR EACH ROW EXECUTE FUNCTION promotions.guard_private_coupon_campaign();
CREATE TRIGGER keep_coupon_binding BEFORE UPDATE OF bound_person_id,creation_request_id,creation_fingerprint ON promotions.coupons
 FOR EACH ROW EXECUTE FUNCTION promotions.keep_coupon_binding();
