-- +goose Up

CREATE TRIGGER support_notify_reply AFTER INSERT ON support.messages FOR EACH ROW EXECUTE FUNCTION support.notify_reply();

CREATE TRIGGER support_notify_resolution AFTER UPDATE OF state ON support.cases FOR EACH ROW EXECUTE FUNCTION support.notify_resolution();
