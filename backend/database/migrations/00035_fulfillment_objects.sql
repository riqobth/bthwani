-- +goose Up
CREATE TABLE fulfillment.deliveries (
    order_id bigint NOT NULL,
    captain_id bigint,
    stage text NOT NULL,
    handoff_code text,
    retry_after timestamp with time zone,
    offer_expires_at timestamp with time zone,
    target_captain_id bigint,
    assignment_fenced boolean DEFAULT true NOT NULL,
    reservation_id bigint,
    target_vehicle_id bigint,
    target_selection_revision bigint,
    target_identity_revision bigint,
    CONSTRAINT deadline_only_while_offered CHECK ((((stage = 'offered'::text) = (offer_expires_at IS NOT NULL)) AND (isfinite(offer_expires_at) IS NOT FALSE))),
    CONSTRAINT deliveries_check CHECK (((stage = ANY (ARRAY['offered'::text, 'withdrawn'::text])) = (captain_id IS NULL))),
    CONSTRAINT deliveries_stage_check CHECK ((stage = ANY (ARRAY['withdrawn'::text, 'offered'::text, 'assigned'::text, 'authorized'::text, 'picked_up'::text, 'delivered'::text]))),
    CONSTRAINT deliveries_target_identity_revision_check CHECK (((target_identity_revision IS NULL) OR (target_identity_revision > 0))),
    CONSTRAINT deliveries_target_selection_revision_check CHECK (((target_selection_revision IS NULL) OR (target_selection_revision > 0))),
    CONSTRAINT handoff_only_in_custody CHECK (((stage = 'picked_up'::text) = (handoff_code IS NOT NULL))),
    CONSTRAINT target_only_while_offered CHECK (((target_captain_id IS NULL) OR (stage = 'offered'::text)))
);

CREATE VIEW fulfillment.delivery_progress AS
 SELECT order_id,
        CASE
            WHEN ((stage = 'offered'::text) AND (offer_expires_at <= statement_timestamp())) THEN 'expired'::text
            ELSE stage
        END AS stage
   FROM fulfillment.deliveries
  WHERE (stage <> 'withdrawn'::text);

CREATE TABLE fulfillment.vehicle_assignment_reservations (
    id bigint NOT NULL,
    kind text NOT NULL,
    task_id bigint NOT NULL,
    claim_revision bigint NOT NULL,
    captain_person_id bigint NOT NULL,
    vehicle_id bigint NOT NULL,
    selection_revision bigint NOT NULL,
    identity_revision bigint NOT NULL,
    policy_version bigint NOT NULL,
    released_at timestamp with time zone,
    release_outcome text,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT vehicle_assignment_reservations_check CHECK (((released_at IS NULL) = (release_outcome IS NULL))),
    CONSTRAINT vehicle_assignment_reservations_claim_revision_check CHECK ((claim_revision > 0)),
    CONSTRAINT vehicle_assignment_reservations_identity_revision_check CHECK ((identity_revision > 0)),
    CONSTRAINT vehicle_assignment_reservations_kind_check CHECK ((kind = ANY (ARRAY['store'::text, 'ride'::text, 'parcel'::text, 'shopping'::text]))),
    CONSTRAINT vehicle_assignment_reservations_policy_version_check CHECK ((policy_version > 0)),
    CONSTRAINT vehicle_assignment_reservations_release_outcome_check CHECK (((release_outcome IS NULL) OR ((char_length(release_outcome) >= 1) AND (char_length(release_outcome) <= 64)))),
    CONSTRAINT vehicle_assignment_reservations_selection_revision_check CHECK ((selection_revision > 0)),
    CONSTRAINT vehicle_assignment_reservations_task_id_check CHECK ((task_id > 0))
);

CREATE TABLE fulfillment.vehicle_registry_history (
    id bigint NOT NULL,
    vehicle_id bigint NOT NULL,
    revision bigint NOT NULL,
    snapshot jsonb NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL
);
