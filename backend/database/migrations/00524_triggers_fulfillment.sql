-- +goose Up
CREATE TRIGGER immutable_external_delivery_event
    BEFORE UPDATE OR DELETE ON fulfillment.external_delivery_events
    FOR EACH ROW EXECUTE FUNCTION fulfillment.keep_external_delivery_evidence();
