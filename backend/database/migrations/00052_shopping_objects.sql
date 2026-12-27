-- +goose Up
CREATE TABLE shopping.grants (
    person_id bigint NOT NULL,
    capability text NOT NULL,
    granted_by bigint,
    granted_at timestamp with time zone DEFAULT now() NOT NULL,
    revoked_at timestamp with time zone,
    CONSTRAINT grants_capability_check CHECK ((capability = ANY (ARRAY['sourcing_manage'::text, 'hub_receive'::text, 'group_assign'::text])))
);

ALTER TABLE shopping.hub_receipts ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME shopping.hub_receipts_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE shopping.legacy_hub_attestations (
    request_id bigint NOT NULL,
    purchase_attempt_id bigint NOT NULL,
    hub_receipt_id bigint NOT NULL,
    actor_id bigint NOT NULL,
    condition_note text NOT NULL,
    previous_receipt jsonb,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL
);

ALTER TABLE shopping.purchase_attempts ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME shopping.purchase_attempts_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

ALTER TABLE shopping.quotes ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME shopping.quotes_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

ALTER TABLE shopping.requests ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME shopping.requests_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE shopping.site_publishers (
    person_id bigint NOT NULL,
    active boolean DEFAULT true NOT NULL
);

CREATE TABLE shopping.site_revisions (
    site_id bigint NOT NULL,
    revision bigint NOT NULL,
    publisher_id bigint,
    origin text DEFAULT 'publisher'::text NOT NULL,
    reason text,
    name text NOT NULL,
    domain text NOT NULL,
    active boolean NOT NULL,
    published_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT site_revisions_check CHECK ((((origin = 'publisher'::text) AND (publisher_id IS NOT NULL) AND (reason IS NULL)) OR ((origin = 'migration'::text) AND (publisher_id IS NULL) AND (reason = 'unapproved_initial_site'::text)))),
    CONSTRAINT site_revisions_revision_check CHECK ((revision > 0))
);

CREATE TABLE shopping.sites (
    id bigint NOT NULL,
    name text NOT NULL,
    domain text NOT NULL,
    active boolean DEFAULT true NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    creation_key uuid,
    created_by uuid,
    CONSTRAINT sites_domain_check CHECK (((domain ~ '^[a-z0-9]+([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]+([a-z0-9-]*[a-z0-9])?)+$'::text) AND (char_length(domain) <= 253))),
    CONSTRAINT sites_name_check CHECK (((char_length(name) >= 1) AND (char_length(name) <= 80) AND (name = btrim(name))))
);

ALTER TABLE shopping.sites ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME shopping.sites_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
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
