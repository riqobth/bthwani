-- +goose Up
CREATE TRIGGER immutable_synthetic_wheel_draw BEFORE UPDATE OR DELETE ON promotions.synthetic_wheel_draws
 FOR EACH ROW EXECUTE FUNCTION promotions.keep_synthetic_wheel_evidence();
CREATE TRIGGER immutable_synthetic_wheel_campaign BEFORE UPDATE OR DELETE ON promotions.synthetic_wheel_campaigns
 FOR EACH ROW EXECUTE FUNCTION promotions.keep_synthetic_wheel_evidence();
