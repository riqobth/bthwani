-- +goose Up
CREATE TRIGGER loyalty_program_revisions_immutable
    BEFORE UPDATE OR DELETE ON promotions.loyalty_program_revisions
    FOR EACH ROW EXECUTE FUNCTION promotions.keep_loyalty_evidence();
