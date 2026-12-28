-- +goose Up

CREATE TABLE fulfillment.captains (
    person_id bigint NOT NULL,
    active boolean NOT NULL,
    available_until timestamp with time zone,
    availability_revision bigint DEFAULT 1 NOT NULL,
    last_minutes integer,
    application_pending boolean DEFAULT false NOT NULL,
    location_revoked_at timestamp with time zone,
    CONSTRAINT captain_pending_not_active CHECK ((NOT (active AND application_pending))),
    CONSTRAINT captains_availability_revision_check CHECK ((availability_revision > 0)),
    CONSTRAINT captains_last_minutes_check CHECK (((last_minutes >= 0) AND (last_minutes <= 1440))),
    CONSTRAINT finite_availability CHECK (isfinite(available_until))
);

CREATE TABLE fulfillment.memberships (
    person_id bigint NOT NULL,
    store_id bigint NOT NULL,
    active boolean NOT NULL
);

CREATE TABLE fulfillment.captain_maintenance_reminders (
    captain_person_id bigint NOT NULL,
    next_due date,
    revision bigint NOT NULL,
    CONSTRAINT captain_maintenance_reminders_next_due_check CHECK (((next_due IS NULL) OR ((next_due >= '1900-01-01'::date) AND (next_due <= '2090-12-31'::date)))),
    CONSTRAINT captain_maintenance_reminders_revision_check CHECK ((revision > 0))
);
