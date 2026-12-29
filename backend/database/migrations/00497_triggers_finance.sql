-- +goose Up
CREATE TRIGGER preserve_cod_discrepancy BEFORE UPDATE OR DELETE ON finance.cod_discrepancies
 FOR EACH ROW EXECUTE FUNCTION finance.preserve_cod_discrepancy();
