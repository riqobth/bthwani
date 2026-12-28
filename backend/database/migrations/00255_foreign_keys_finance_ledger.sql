-- +goose Up
ALTER TABLE ONLY finance.postings
    ADD CONSTRAINT postings_account_id_fkey FOREIGN KEY (account_id) REFERENCES finance.accounts(id);

ALTER TABLE ONLY finance.postings
    ADD CONSTRAINT postings_entry_id_fkey FOREIGN KEY (entry_id) REFERENCES finance.journal_entries(id);
