-- +goose Up
CREATE TABLE support.cases (
    id bigint NOT NULL,
    order_id bigint NOT NULL,
    customer_id bigint NOT NULL,
    request_id uuid NOT NULL,
    subject text NOT NULL,
    state text DEFAULT 'open'::text NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    resolved_by bigint,
    resolved_at timestamp with time zone,
    resolution text,
    CONSTRAINT cases_check CHECK ((((state = 'open'::text) AND (resolved_by IS NULL) AND (resolved_at IS NULL)) OR ((state = 'resolved'::text) AND (resolved_by IS NOT NULL) AND (resolved_at IS NOT NULL)))),
    CONSTRAINT cases_check1 CHECK (((resolution IS NULL) OR ((state = 'resolved'::text) AND ((char_length(resolution) >= 1) AND (char_length(resolution) <= 1000)) AND (resolution = btrim(resolution)) AND (resolution !~ '[[:cntrl:]]'::text)))),
    CONSTRAINT cases_state_check CHECK ((state = ANY (ARRAY['open'::text, 'resolved'::text]))),
    CONSTRAINT cases_subject_check CHECK (((char_length(subject) >= 1) AND (char_length(subject) <= 120) AND (subject = btrim(subject)) AND (subject !~ '[[:cntrl:]]'::text)))
);

CREATE TABLE support.escalations (
    case_id bigint NOT NULL,
    actor_id bigint NOT NULL,
    request_id uuid NOT NULL,
    reason text NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT escalations_reason_check CHECK (((char_length(reason) >= 1) AND (char_length(reason) <= 1000) AND (reason = btrim(reason)) AND (reason !~ '[[:cntrl:]]'::text)))
);

CREATE TABLE support.internal_notes (
    id bigint NOT NULL,
    case_id bigint NOT NULL,
    operator_id bigint NOT NULL,
    request_id uuid NOT NULL,
    body text NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT internal_notes_body_check CHECK (((char_length(body) >= 1) AND (char_length(body) <= 1000) AND (body = btrim(body)) AND (body !~ '[[:cntrl:]]'::text)))
);

CREATE TABLE support.messages (
    id bigint NOT NULL,
    case_id bigint NOT NULL,
    actor_id bigint NOT NULL,
    role text NOT NULL,
    request_id uuid NOT NULL,
    body text NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT messages_body_check CHECK (((char_length(body) >= 1) AND (char_length(body) <= 1000) AND (body = btrim(body)) AND (body !~ '[[:cntrl:]]'::text))),
    CONSTRAINT messages_role_check CHECK ((role = ANY (ARRAY['customer'::text, 'operator'::text])))
);

CREATE TABLE support.notifications (
    id bigint NOT NULL,
    case_id bigint NOT NULL,
    customer_id bigint NOT NULL,
    kind text NOT NULL,
    message_id bigint,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    read_at timestamp with time zone,
    CONSTRAINT notifications_check CHECK ((((kind = 'reply'::text) AND (message_id IS NOT NULL)) OR ((kind = 'resolved'::text) AND (message_id IS NULL)))),
    CONSTRAINT notifications_kind_check CHECK ((kind = ANY (ARRAY['reply'::text, 'resolved'::text])))
);

ALTER TABLE support.cases ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME support.cases_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

ALTER TABLE support.internal_notes ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME support.internal_notes_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

ALTER TABLE support.messages ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME support.messages_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

ALTER TABLE support.notifications ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME support.notifications_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);
