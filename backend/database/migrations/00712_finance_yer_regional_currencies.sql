-- +goose Up
-- Separate YER-SANAA and YER-ADEN in the core finance ledger and subscriptions
-- while keeping all existing ISO 4217 3-letter currency codes (including YER).
-- Because finance.accounts is UNIQUE on (owner_type, owner_id, account_kind, currency),
-- YER-SANAA and YER-ADEN balances are strictly isolated and never commingled.

ALTER TABLE finance.accounts
    DROP CONSTRAINT IF EXISTS accounts_currency_check,
    ADD CONSTRAINT accounts_currency_check CHECK (currency ~ '^(?:[A-Z]{3}|YER-SANAA|YER-ADEN)$');

ALTER TABLE finance.journal_entries
    DROP CONSTRAINT IF EXISTS journal_entries_currency_check,
    ADD CONSTRAINT journal_entries_currency_check CHECK (currency ~ '^(?:[A-Z]{3}|YER-SANAA|YER-ADEN)$');

ALTER TABLE finance.service_subscriptions
    DROP CONSTRAINT IF EXISTS service_subscriptions_currency_check,
    ADD CONSTRAINT service_subscriptions_currency_check CHECK (currency ~ '^(?:[A-Z]{3}|YER-SANAA|YER-ADEN)$');

ALTER TABLE finance.subscription_invoices
    DROP CONSTRAINT IF EXISTS subscription_invoices_currency_check,
    ADD CONSTRAINT subscription_invoices_currency_check CHECK (currency ~ '^(?:[A-Z]{3}|YER-SANAA|YER-ADEN)$');

-- +goose Down
ALTER TABLE finance.subscription_invoices
    DROP CONSTRAINT IF EXISTS subscription_invoices_currency_check,
    ADD CONSTRAINT subscription_invoices_currency_check CHECK (currency ~ '^[A-Z]{3}$');

ALTER TABLE finance.service_subscriptions
    DROP CONSTRAINT IF EXISTS service_subscriptions_currency_check,
    ADD CONSTRAINT service_subscriptions_currency_check CHECK (currency ~ '^[A-Z]{3}$');

ALTER TABLE finance.journal_entries
    DROP CONSTRAINT IF EXISTS journal_entries_currency_check,
    ADD CONSTRAINT journal_entries_currency_check CHECK (currency ~ '^[A-Z]{3}$');

ALTER TABLE finance.accounts
    DROP CONSTRAINT IF EXISTS accounts_currency_check,
    ADD CONSTRAINT accounts_currency_check CHECK (currency ~ '^[A-Z]{3}$');
