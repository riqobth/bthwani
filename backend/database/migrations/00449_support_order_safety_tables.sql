-- +goose Up
CREATE TABLE support.order_safety_escalations (
 hold_id bigint PRIMARY KEY REFERENCES commerce.order_safety_commands(id),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE support.order_safety_resolutions (
 hold_id bigint PRIMARY KEY REFERENCES support.order_safety_escalations(hold_id),
 request_id uuid NOT NULL UNIQUE CHECK(request_id<>'00000000-0000-0000-0000-000000000000'),
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 reason text NOT NULL CHECK(commerce.valid_order_safety_reason(reason)),
 resolved_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
