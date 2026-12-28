-- +goose Up
CREATE TRIGGER preserve_captain_appeal_original_trg
    BEFORE UPDATE OR DELETE ON support.captain_appeals
    FOR EACH ROW EXECUTE FUNCTION support.preserve_captain_appeal_original();
