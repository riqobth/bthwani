-- +goose Up
-- +goose StatementBegin
ALTER TABLE commerce.order_message_audio
    DROP CONSTRAINT IF EXISTS order_message_audio_content_check,
    ADD CONSTRAINT order_message_audio_content_check CHECK (((octet_length(content) >= 12) AND (octet_length(content) <= 5242880)));

ALTER TABLE commerce.order_message_documents
    DROP CONSTRAINT IF EXISTS order_message_documents_content_check,
    ADD CONSTRAINT order_message_documents_content_check CHECK (((octet_length(content) >= 12) AND (octet_length(content) <= 5242880)));
-- +goose StatementEnd

-- +goose Down
-- +goose StatementBegin
ALTER TABLE commerce.order_message_audio
    DROP CONSTRAINT IF EXISTS order_message_audio_content_check,
    ADD CONSTRAINT order_message_audio_content_check CHECK (((octet_length(content) >= 12) AND (octet_length(content) <= 1048576)));

ALTER TABLE commerce.order_message_documents
    DROP CONSTRAINT IF EXISTS order_message_documents_content_check,
    ADD CONSTRAINT order_message_documents_content_check CHECK (((octet_length(content) >= 12) AND (octet_length(content) <= 1048576)));
-- +goose StatementEnd
