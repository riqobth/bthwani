-- +goose Up
ALTER TABLE ONLY finance.captain_pay_cutover
    ADD CONSTRAINT captain_pay_cutover_pkey PRIMARY KEY (singleton);

ALTER TABLE ONLY finance.legacy_captain_pay_resolutions
    ADD CONSTRAINT legacy_captain_pay_resolutions_order_id_assignment_revision_key UNIQUE (order_id, assignment_revision);

ALTER TABLE ONLY finance.legacy_captain_pay_resolutions
    ADD CONSTRAINT legacy_captain_pay_resolutions_pkey PRIMARY KEY (request_id);

ALTER TABLE ONLY finance.synthetic_captain_earnings
    ADD CONSTRAINT synthetic_captain_earnings_entry_id_key UNIQUE (entry_id);

ALTER TABLE ONLY finance.synthetic_captain_earnings
    ADD CONSTRAINT synthetic_captain_earnings_pkey PRIMARY KEY (order_id);

ALTER TABLE ONLY finance.synthetic_captain_pay_approvers
    ADD CONSTRAINT synthetic_captain_pay_approvers_pkey PRIMARY KEY (person_id);

ALTER TABLE ONLY finance.synthetic_captain_pay_assignments
    ADD CONSTRAINT synthetic_captain_pay_assignm_order_id_assignment_revision__key UNIQUE (order_id, assignment_revision, captain_id);

ALTER TABLE ONLY finance.synthetic_captain_pay_assignments
    ADD CONSTRAINT synthetic_captain_pay_assignments_pkey PRIMARY KEY (order_id, assignment_revision);

ALTER TABLE ONLY finance.synthetic_captain_pay_policies
    ADD CONSTRAINT synthetic_captain_pay_policies_pkey PRIMARY KEY (version);

ALTER TABLE ONLY finance.synthetic_captain_pay_policies
    ADD CONSTRAINT synthetic_captain_pay_policies_request_id_key UNIQUE (request_id);

CREATE INDEX synthetic_captain_pay_policies_currency_version_idx ON finance.synthetic_captain_pay_policies USING btree (currency, version DESC);
