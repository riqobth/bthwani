-- +goose Up
CREATE TRIGGER immutable_offer_preparation_note_policies BEFORE UPDATE OR DELETE ON catalog.offer_preparation_note_policies
 FOR EACH ROW EXECUTE FUNCTION catalog.preserve_offer_preparation_note_policy();
