-- +goose Up
CREATE TRIGGER guard_platform_offer_terms BEFORE UPDATE ON promotions.coupons
 FOR EACH ROW EXECUTE FUNCTION promotions.guard_platform_offer_terms();
CREATE TRIGGER capture_platform_offer AFTER INSERT ON promotions.order_redemptions
 FOR EACH ROW EXECUTE FUNCTION finance.capture_platform_offer();
CREATE TRIGGER guard_platform_campaign_terms BEFORE UPDATE ON promotions.campaigns
 FOR EACH ROW EXECUTE FUNCTION promotions.guard_platform_campaign_terms();
