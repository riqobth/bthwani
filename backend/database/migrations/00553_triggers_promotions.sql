-- +goose Up
CREATE TRIGGER completed_loyalty_terms_immutable BEFORE UPDATE OR DELETE ON promotions.completed_loyalty_terms
 FOR EACH ROW EXECUTE FUNCTION promotions.keep_loyalty_evidence();
CREATE TRIGGER completed_loyalty_earnings_immutable BEFORE UPDATE OR DELETE ON promotions.completed_loyalty_earnings
 FOR EACH ROW EXECUTE FUNCTION promotions.keep_loyalty_evidence();
CREATE TRIGGER loyalty_refund_adjustments_immutable BEFORE UPDATE OR DELETE ON promotions.loyalty_refund_adjustments
 FOR EACH ROW EXECUTE FUNCTION promotions.keep_loyalty_evidence();
