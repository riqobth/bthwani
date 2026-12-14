-- +goose Up
ALTER TABLE scope_probe.stores ADD CONSTRAINT store_name_nonempty CHECK (char_length(name) > 0);
ALTER TABLE scope_probe.stores ADD CONSTRAINT store_id_js_safe CHECK (id BETWEEN 1 AND 9007199254740991);
-- +goose Down
ALTER TABLE scope_probe.stores DROP CONSTRAINT store_id_js_safe;
ALTER TABLE scope_probe.stores DROP CONSTRAINT store_name_nonempty;
