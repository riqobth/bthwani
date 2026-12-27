-- +goose Up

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

CREATE TABLE fulfillment.legacy_active_task_inventory (
    kind text NOT NULL,
    task_id bigint NOT NULL,
    captain_person_id bigint NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    resolved_at timestamp with time zone,
    CONSTRAINT legacy_active_task_inventory_kind_check CHECK ((kind = ANY (ARRAY['store'::text, 'ride'::text, 'parcel'::text]))),
    CONSTRAINT legacy_active_task_inventory_task_id_check CHECK ((task_id > 0))
);

CREATE TABLE fulfillment.vehicle_assignment_activation (
    id smallint NOT NULL,
    active boolean DEFAULT false NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    activated_by bigint,
    activated_at timestamp with time zone,
    CONSTRAINT vehicle_assignment_activation_check CHECK ((((NOT active) AND (activated_by IS NULL) AND (activated_at IS NULL)) OR (active AND (activated_by IS NOT NULL) AND (activated_at IS NOT NULL)))),
    CONSTRAINT vehicle_assignment_activation_id_check CHECK ((id = 1)),
    CONSTRAINT vehicle_assignment_activation_revision_check CHECK ((revision > 0))
);

CREATE TABLE fulfillment.vehicle_assignment_commands (
    actor_id bigint NOT NULL,
    request_id uuid NOT NULL,
    scope text NOT NULL,
    command jsonb NOT NULL,
    result jsonb NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT vehicle_assignment_commands_request_id_check CHECK ((request_id <> '00000000-0000-0000-0000-000000000000'::uuid)),
    CONSTRAINT vehicle_assignment_commands_scope_check CHECK (((char_length(scope) >= 1) AND (char_length(scope) <= 80)))
);

CREATE TABLE fulfillment.vehicle_assignment_operators (
    person_id bigint NOT NULL,
    active boolean DEFAULT true NOT NULL
);

ALTER TABLE fulfillment.vehicle_assignment_reservations ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME fulfillment.vehicle_assignment_reservations_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

INSERT INTO fulfillment.vehicle_assignment_activation (id, active, revision, activated_by, activated_at) VALUES
	(1, false, 1, NULL, NULL);
