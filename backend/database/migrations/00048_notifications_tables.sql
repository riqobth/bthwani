-- +goose Up
CREATE TABLE notifications.android_devices (
    installation_id uuid NOT NULL,
    person_id bigint NOT NULL,
    role_name text NOT NULL,
    token text NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT android_devices_role_name_check CHECK ((role_name = ANY (ARRAY['customer'::text, 'merchant'::text, 'captain'::text]))),
    CONSTRAINT android_devices_token_check CHECK (((char_length(token) >= 20) AND (char_length(token) <= 4096) AND (token ~ '^[A-Za-z0-9_:-]+$'::text)))
);

CREATE TABLE notifications.address_arrival_bells (
    address_id bigint NOT NULL,
    mode text NOT NULL,
    quiet_start integer,
    quiet_end integer,
    revision bigint NOT NULL,
    CONSTRAINT address_arrival_bells_check CHECK ((((quiet_start IS NULL) AND (quiet_end IS NULL)) OR ((quiet_start IS NOT NULL) AND (quiet_end IS NOT NULL) AND ((quiet_start >= 0) AND (quiet_start <= 1439)) AND ((quiet_end >= 0) AND (quiet_end <= 1439)) AND (quiet_start <> quiet_end)))),
    CONSTRAINT address_arrival_bells_mode_check CHECK ((mode = ANY (ARRAY['sound'::text, 'vibrate'::text, 'silent'::text]))),
    CONSTRAINT address_arrival_bells_revision_check CHECK ((revision > 0))
);

CREATE TABLE notifications.order_push_queue (
    id bigint NOT NULL,
    installation_id uuid NOT NULL,
    message_id bigint,
    offer_order_id bigint,
    offer_expires_at timestamp with time zone,
    attempts integer DEFAULT 0 NOT NULL,
    available_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    lease_id uuid,
    lease_until timestamp with time zone,
    CONSTRAINT order_push_queue_check CHECK ((((message_id IS NOT NULL) AND (offer_order_id IS NULL) AND (offer_expires_at IS NULL)) OR ((message_id IS NULL) AND (offer_order_id IS NOT NULL) AND (offer_expires_at IS NOT NULL))))
);

ALTER TABLE notifications.order_push_queue ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME notifications.order_push_queue_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);
