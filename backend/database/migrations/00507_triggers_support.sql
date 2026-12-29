-- +goose Up
CREATE TRIGGER preserve_cod_referral BEFORE UPDATE OR DELETE ON support.cod_referral_reviews
 FOR EACH ROW EXECUTE FUNCTION support.preserve_cod_referral();
