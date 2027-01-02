-- +goose Up
-- Extend commerce.orders currency check constraint to accept regional Yemeni Rial codes
-- (YER-SANAA and YER-ADEN), matching finance tables from migration 00712.
ALTER TABLE commerce.orders DROP CONSTRAINT orders_currency_check;
ALTER TABLE commerce.orders ADD CONSTRAINT orders_currency_check
    CHECK (currency ~ '^(?:[A-Z]{3}|YER-SANAA|YER-ADEN)$');

-- +goose Down
ALTER TABLE commerce.orders DROP CONSTRAINT orders_currency_check;
ALTER TABLE commerce.orders ADD CONSTRAINT orders_currency_check
    CHECK (currency ~ '^[A-Z]{3}$');
