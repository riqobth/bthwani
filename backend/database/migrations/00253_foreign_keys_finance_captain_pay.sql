-- +goose Up
ALTER TABLE ONLY finance.legacy_captain_pay_resolutions
    ADD CONSTRAINT legacy_captain_pay_resolution_order_id_assignment_revision_fkey FOREIGN KEY (order_id, assignment_revision, captain_id) REFERENCES finance.synthetic_captain_pay_assignments(order_id, assignment_revision, captain_id);

ALTER TABLE ONLY finance.legacy_captain_pay_resolutions
    ADD CONSTRAINT legacy_captain_pay_resolutions_policy_version_fkey FOREIGN KEY (policy_version) REFERENCES finance.synthetic_captain_pay_policies(version);

ALTER TABLE ONLY finance.legacy_captain_pay_resolutions
    ADD CONSTRAINT legacy_captain_pay_resolutions_reviewer_id_fkey FOREIGN KEY (reviewer_id) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.synthetic_captain_earnings
    ADD CONSTRAINT synthetic_captain_earnings_entry_id_fkey FOREIGN KEY (entry_id) REFERENCES finance.journal_entries(id);

ALTER TABLE ONLY finance.synthetic_captain_earnings
    ADD CONSTRAINT synthetic_captain_earnings_order_id_assignment_revision_ca_fkey FOREIGN KEY (order_id, assignment_revision, captain_id) REFERENCES finance.synthetic_captain_pay_assignments(order_id, assignment_revision, captain_id);

ALTER TABLE ONLY finance.synthetic_captain_pay_approvers
    ADD CONSTRAINT synthetic_captain_pay_approvers_person_id_fkey FOREIGN KEY (person_id) REFERENCES identity.people(id);

ALTER TABLE ONLY finance.synthetic_captain_pay_assignments
    ADD CONSTRAINT synthetic_captain_pay_assignm_order_id_assignment_revision_fkey FOREIGN KEY (order_id, assignment_revision) REFERENCES fulfillment.events(order_id, revision);

ALTER TABLE ONLY finance.synthetic_captain_pay_assignments
    ADD CONSTRAINT synthetic_captain_pay_assignments_captain_id_fkey FOREIGN KEY (captain_id) REFERENCES fulfillment.captains(person_id);

ALTER TABLE ONLY finance.synthetic_captain_pay_assignments
    ADD CONSTRAINT synthetic_captain_pay_assignments_policy_version_fkey FOREIGN KEY (policy_version) REFERENCES finance.synthetic_captain_pay_policies(version);

ALTER TABLE ONLY finance.synthetic_captain_pay_policies
    ADD CONSTRAINT synthetic_captain_pay_policies_approved_by_fkey FOREIGN KEY (approved_by) REFERENCES identity.people(id);
