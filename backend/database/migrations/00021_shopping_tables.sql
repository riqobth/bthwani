-- +goose Up
CREATE TABLE shopping.delivery_destinations (
    request_id bigint NOT NULL,
    selection jsonb NOT NULL,
    source_address_id bigint,
    source_address_revision bigint,
    service_area_id bigint NOT NULL,
    service_area_name text NOT NULL,
    city_id bigint NOT NULL,
    city_name text NOT NULL,
    address text NOT NULL,
    recipient_name text NOT NULL,
    latitude double precision,
    longitude double precision,
    attached_from_revision bigint,
    captured_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT delivery_destinations_address_check CHECK (((char_length(address) >= 1) AND (char_length(address) <= 240) AND (address = btrim(address)) AND (address !~ '[[:cntrl:]]'::text))),
    CONSTRAINT delivery_destinations_attached_from_revision_check CHECK (((attached_from_revision IS NULL) OR (attached_from_revision > 0))),
    CONSTRAINT delivery_destinations_check CHECK (((source_address_id IS NULL) = (source_address_revision IS NULL))),
    CONSTRAINT delivery_destinations_check1 CHECK ((((latitude IS NULL) AND (longitude IS NULL)) OR ((latitude IS NOT NULL) AND (longitude IS NOT NULL) AND ((latitude >= ('-90'::integer)::double precision) AND (latitude <= (90)::double precision)) AND ((longitude >= ('-180'::integer)::double precision) AND (longitude <= (180)::double precision))))),
    CONSTRAINT delivery_destinations_recipient_name_check CHECK (((char_length(recipient_name) >= 1) AND (char_length(recipient_name) <= 100) AND (recipient_name = btrim(recipient_name)) AND (recipient_name !~ '[[:cntrl:]]'::text)))
);

CREATE TABLE shopping.quotes (
    id bigint NOT NULL,
    request_id bigint NOT NULL,
    revision bigint NOT NULL,
    currency text NOT NULL,
    product_minor bigint NOT NULL,
    international_ship_minor bigint DEFAULT 0 NOT NULL,
    duties_fees_minor bigint DEFAULT 0 NOT NULL,
    local_delivery_minor bigint DEFAULT 0 NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    accepted_at timestamp with time zone,
    created_by bigint NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    estimated_delivery_at timestamp with time zone,
    destination_request_id bigint,
    CONSTRAINT quotes_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT quotes_duties_fees_minor_check CHECK ((duties_fees_minor >= 0)),
    CONSTRAINT quotes_international_ship_minor_check CHECK ((international_ship_minor >= 0)),
    CONSTRAINT quotes_local_delivery_minor_check CHECK ((local_delivery_minor >= 0)),
    CONSTRAINT quotes_product_minor_check CHECK ((product_minor > 0)),
    CONSTRAINT quotes_revision_check CHECK ((revision >= 1)),
    CONSTRAINT shopping_quote_destination_request CHECK (((destination_request_id IS NULL) OR (destination_request_id = request_id))),
    CONSTRAINT shopping_quote_safe_total CHECK ((((((product_minor)::numeric + (international_ship_minor)::numeric) + (duties_fees_minor)::numeric) + (local_delivery_minor)::numeric) <= ('9007199254740991'::bigint)::numeric))
);

CREATE TABLE shopping.requests (
    id bigint NOT NULL,
    customer_person_id bigint NOT NULL,
    product_url text NOT NULL,
    options_text text DEFAULT ''::text NOT NULL,
    quantity bigint NOT NULL,
    state text DEFAULT 'draft'::text NOT NULL,
    accepted_quote_revision bigint,
    purchase_ref text,
    revision bigint DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    creation_key uuid,
    site_id bigint,
    site_name text,
    CONSTRAINT requests_accepted_quote_revision_check CHECK (((accepted_quote_revision IS NULL) OR (accepted_quote_revision >= 1))),
    CONSTRAINT requests_options_text_check CHECK ((char_length(options_text) <= 500)),
    CONSTRAINT requests_product_url_check CHECK (((product_url ~ '^https?://'::text) AND (char_length(product_url) <= 2048))),
    CONSTRAINT requests_purchase_ref_check CHECK (((purchase_ref IS NULL) OR (char_length(purchase_ref) <= 128))),
    CONSTRAINT requests_quantity_check CHECK ((quantity >= 1)),
    CONSTRAINT requests_revision_check CHECK ((revision >= 1)),
    CONSTRAINT requests_state_check CHECK ((state = ANY (ARRAY['draft'::text, 'quoted'::text, 'accepted'::text, 'purchasing'::text, 'purchase_unknown'::text, 'purchased'::text, 'received_hub'::text, 'grouped_assigned'::text, 'delivered'::text, 'group_assignment_unverified'::text, 'delivery_unverified'::text, 'legacy_delivery_confirmed'::text, 'legacy_hub_unverified'::text, 'cancelled'::text]))),
    CONSTRAINT shopping_request_creation_key_nonzero CHECK (((creation_key IS NULL) OR (creation_key <> '00000000-0000-0000-0000-000000000000'::uuid)))
);

CREATE TABLE shopping.purchase_attempts (
    id bigint NOT NULL,
    request_id bigint NOT NULL,
    command_id uuid NOT NULL,
    status text NOT NULL,
    external_ref text,
    diagnostic_code text,
    created_by bigint NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    expected_revision bigint,
    quote_revision bigint,
    CONSTRAINT purchase_attempts_diagnostic_code_check CHECK (((diagnostic_code IS NULL) OR (char_length(diagnostic_code) <= 256))),
    CONSTRAINT purchase_attempts_external_ref_check CHECK (((external_ref IS NULL) OR (char_length(external_ref) <= 128))),
    CONSTRAINT purchase_attempts_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'confirmed'::text, 'failed'::text, 'unknown'::text]))),
    CONSTRAINT shopping_purchase_intent_binding CHECK ((((expected_revision IS NULL) AND (quote_revision IS NULL)) OR ((expected_revision IS NOT NULL) AND (quote_revision IS NOT NULL) AND (expected_revision > 0) AND (quote_revision > 0))))
);

CREATE TABLE shopping.purchase_events (
    attempt_id bigint NOT NULL,
    status text NOT NULL,
    from_revision bigint NOT NULL,
    to_revision bigint NOT NULL,
    external_ref text,
    diagnostic_code text,
    recorded_by bigint NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT purchase_events_check CHECK ((to_revision = (from_revision + 1))),
    CONSTRAINT purchase_events_check1 CHECK ((((status = 'confirmed'::text) AND (external_ref IS NOT NULL) AND (btrim(external_ref) <> ''::text)) OR ((status <> 'confirmed'::text) AND (external_ref IS NULL) AND (diagnostic_code IS NOT NULL) AND (btrim(diagnostic_code) <> ''::text)))),
    CONSTRAINT purchase_events_diagnostic_code_check CHECK (((diagnostic_code IS NULL) OR (char_length(diagnostic_code) <= 256))),
    CONSTRAINT purchase_events_external_ref_check CHECK (((external_ref IS NULL) OR (char_length(external_ref) <= 128))),
    CONSTRAINT purchase_events_from_revision_check CHECK ((from_revision > 0)),
    CONSTRAINT purchase_events_status_check CHECK ((status = ANY (ARRAY['confirmed'::text, 'failed'::text, 'unknown'::text])))
);

CREATE TABLE shopping.hub_receipts (
    id bigint NOT NULL,
    request_id bigint NOT NULL,
    condition_note text DEFAULT ''::text NOT NULL,
    received_by bigint NOT NULL,
    received_at timestamp with time zone DEFAULT now() NOT NULL,
    purchase_attempt_id bigint,
    from_revision bigint,
    CONSTRAINT hub_receipts_condition_note_check CHECK ((char_length(condition_note) <= 500)),
    CONSTRAINT shopping_receipt_binding CHECK ((((purchase_attempt_id IS NULL) AND (from_revision IS NULL)) OR ((purchase_attempt_id IS NOT NULL) AND (from_revision IS NOT NULL) AND (from_revision > 0))))
);

CREATE TABLE shopping.grants (
    person_id bigint NOT NULL,
    capability text NOT NULL,
    granted_by bigint,
    granted_at timestamp with time zone DEFAULT now() NOT NULL,
    revoked_at timestamp with time zone,
    CONSTRAINT grants_capability_check CHECK ((capability = ANY (ARRAY['sourcing_manage'::text, 'hub_receive'::text, 'group_assign'::text])))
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

ALTER TABLE shopping.hub_receipts ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME shopping.hub_receipts_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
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

ALTER TABLE shopping.sites ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME shopping.sites_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);
