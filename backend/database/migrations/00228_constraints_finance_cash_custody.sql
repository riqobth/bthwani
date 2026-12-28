-- +goose Up
ALTER TABLE ONLY finance.captain_coverage_totals
    ADD CONSTRAINT captain_coverage_totals_pkey PRIMARY KEY (captain_id, currency);

ALTER TABLE ONLY finance.cod_custody
    ADD CONSTRAINT cod_custody_collect_request_id_key UNIQUE (collect_request_id);

ALTER TABLE ONLY finance.cod_custody
    ADD CONSTRAINT cod_custody_handover_request_id_key UNIQUE (handover_request_id);

ALTER TABLE ONLY finance.cod_custody
    ADD CONSTRAINT cod_custody_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY finance.cod_reservations
    ADD CONSTRAINT cod_reservations_pkey PRIMARY KEY (order_id, assignment_revision);

ALTER TABLE ONLY finance.cod_source_allocations
    ADD CONSTRAINT cod_source_allocations_pkey PRIMARY KEY (order_id, assignment_revision);

CREATE INDEX cod_custody_captain_idx ON finance.cod_custody USING btree (captain_person_id, collected_at DESC);

CREATE INDEX cod_custody_status_idx ON finance.cod_custody USING btree (status, collected_at DESC);

CREATE UNIQUE INDEX cod_one_active_reservation ON finance.cod_reservations USING btree (order_id) WHERE (state = 'reserved'::text);

CREATE INDEX cod_reserved_account ON finance.cod_reservations USING btree (account_id) WHERE (state = 'reserved'::text);
