-- +goose Up

CREATE TABLE fulfillment.delivery_arrivals (
    order_id bigint NOT NULL,
    captain_id bigint NOT NULL,
    arrived_at timestamp with time zone NOT NULL,
    alert_mode text NOT NULL,
    reminder_mode text NOT NULL,
    acknowledged_at timestamp with time zone,
    resolved_at timestamp with time zone,
    contact_case_id bigint,
    resolved_by bigint,
    resolution text,
    CONSTRAINT delivery_arrivals_alert_mode_check CHECK ((alert_mode = ANY (ARRAY['sound'::text, 'vibrate'::text, 'silent'::text]))),
    CONSTRAINT delivery_arrivals_check CHECK ((((resolved_at IS NULL) AND (resolved_by IS NULL) AND (resolution IS NULL)) OR ((resolved_at IS NOT NULL) AND (resolved_by IS NOT NULL) AND (resolution IS NOT NULL) AND ((char_length(resolution) >= 1) AND (char_length(resolution) <= 1000)) AND (resolution = btrim(resolution)) AND (resolution !~ '[[:cntrl:]]'::text)))),
    CONSTRAINT delivery_arrivals_check1 CHECK (((acknowledged_at IS NULL) OR (acknowledged_at >= arrived_at))),
    CONSTRAINT delivery_arrivals_check2 CHECK (((resolved_at IS NULL) OR (resolved_at >= (arrived_at + '00:05:00'::interval)))),
    CONSTRAINT delivery_arrivals_reminder_mode_check CHECK ((reminder_mode = ANY (ARRAY['sound'::text, 'vibrate'::text, 'silent'::text])))
);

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

CREATE TABLE fulfillment.arrival_challenges (
    order_id bigint NOT NULL,
    captain_id bigint NOT NULL,
    challenge_id uuid NOT NULL,
    expires_at timestamp with time zone NOT NULL
);

CREATE TABLE fulfillment.pickup_locations (
    order_id bigint NOT NULL,
    store_name text NOT NULL,
    city text NOT NULL,
    address text NOT NULL,
    CONSTRAINT pickup_locations_address_check CHECK (((char_length(address) >= 1) AND (char_length(address) <= 240))),
    CONSTRAINT pickup_locations_city_check CHECK (((char_length(city) >= 1) AND (char_length(city) <= 100))),
    CONSTRAINT pickup_locations_store_name_check CHECK (((char_length(store_name) >= 1) AND (char_length(store_name) <= 100)))
);

CREATE TABLE fulfillment.events (
    order_id bigint NOT NULL,
    revision bigint NOT NULL,
    actor_id bigint NOT NULL,
    action text NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL
);
