-- +goose Up
ALTER TABLE ONLY finance.accounts
    ADD CONSTRAINT accounts_owner_type_owner_id_account_kind_currency_key UNIQUE (owner_type, owner_id, account_kind, currency);

ALTER TABLE ONLY finance.accounts
    ADD CONSTRAINT accounts_pkey PRIMARY KEY (id);

ALTER TABLE ONLY finance.journal_entries
    ADD CONSTRAINT journal_entries_idempotency_key_key UNIQUE (idempotency_key);

ALTER TABLE ONLY finance.journal_entries
    ADD CONSTRAINT journal_entries_pkey PRIMARY KEY (id);

ALTER TABLE ONLY finance.postings
    ADD CONSTRAINT postings_pkey PRIMARY KEY (id);

CREATE INDEX order_refund_reference_idx ON finance.journal_entries USING btree (reference_id) WHERE (reference_type = 'order_refund'::text);

CREATE INDEX postings_account_idx ON finance.postings USING btree (account_id, id);

CREATE INDEX postings_entry_idx ON finance.postings USING btree (entry_id);
