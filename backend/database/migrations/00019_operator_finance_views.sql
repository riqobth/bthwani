-- +goose Up
CREATE VIEW finance.operator_accounts AS
    SELECT id, owner_type, owner_id, account_kind, currency, balance_minor
    FROM finance.accounts;
GRANT SELECT ON finance.operator_accounts TO scope_runtime;
