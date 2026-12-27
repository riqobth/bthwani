-- +goose Up
CREATE TABLE logistics.parcel_requests (
    id bigint NOT NULL,
    customer_person_id bigint NOT NULL,
    pickup_area_id bigint NOT NULL,
    pickup_address text NOT NULL,
    dropoff_area_id bigint NOT NULL,
    dropoff_address text NOT NULL,
    recipient_name text NOT NULL,
    parcel_description text NOT NULL,
    status text DEFAULT 'requested'::text NOT NULL,
    quote_minor bigint,
    quote_currency text,
    operator_note text DEFAULT ''::text NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    request_id uuid,
    captain_person_id bigint,
    quote_approved_revision bigint,
    quote_expires_at timestamp with time zone,
    handoff_code text,
    proof_retry_after timestamp with time zone,
    exception_reason text,
    exception_note text DEFAULT ''::text NOT NULL,
    exception_count integer DEFAULT 0 NOT NULL,
    exception_at timestamp with time zone,
    item_type text,
    size_class text,
    weight_grams integer,
    fragile boolean DEFAULT false NOT NULL,
    pickup_access_note text,
    dropoff_access_note text,
    pickup_latitude double precision,
    pickup_longitude double precision,
    dropoff_latitude double precision,
    dropoff_longitude double precision,
    parcel_policy_version bigint,
    reservation_id bigint,
    CONSTRAINT parcel_exception_recorded CHECK ((((status <> ALL (ARRAY['exception'::text, 'returned'::text])) OR ((exception_count >= 1) AND (exception_reason IS NOT NULL) AND (exception_at IS NOT NULL))) AND ((exception_count = 0) = (exception_reason IS NULL)) AND ((exception_count = 0) = (exception_at IS NULL)))),
    CONSTRAINT parcel_handoff_in_custody CHECK (((status = 'in_transit'::text) = (handoff_code IS NOT NULL))),
    CONSTRAINT parcel_quote_approval_revision CHECK (((quote_approved_revision IS NULL) OR ((quote_approved_revision > 0) AND (quote_approved_revision <= revision) AND (quote_minor IS NOT NULL)))),
    CONSTRAINT parcel_requests_check CHECK (((quote_minor IS NULL) = (quote_currency IS NULL))),
    CONSTRAINT parcel_requests_dropoff_access_note_check CHECK (((dropoff_access_note IS NULL) OR ((char_length(dropoff_access_note) >= 1) AND (char_length(dropoff_access_note) <= 160) AND (dropoff_access_note !~ '[[:cntrl:]]'::text)))),
    CONSTRAINT parcel_requests_dropoff_address_check CHECK (((dropoff_address = btrim(dropoff_address)) AND ((char_length(dropoff_address) >= 1) AND (char_length(dropoff_address) <= 240)) AND (dropoff_address !~ '[[:cntrl:]]'::text))),
    CONSTRAINT parcel_requests_dropoff_pin_check CHECK ((((dropoff_latitude IS NULL) AND (dropoff_longitude IS NULL)) OR ((dropoff_latitude IS NOT NULL) AND (dropoff_longitude IS NOT NULL) AND (dropoff_latitude = dropoff_latitude) AND (dropoff_longitude = dropoff_longitude) AND ((dropoff_latitude >= ('-90'::integer)::double precision) AND (dropoff_latitude <= (90)::double precision)) AND ((dropoff_longitude >= ('-180'::integer)::double precision) AND (dropoff_longitude <= (180)::double precision))))),
    CONSTRAINT parcel_requests_exception_count_check CHECK ((exception_count >= 0)),
    CONSTRAINT parcel_requests_exception_note_check CHECK (((char_length(exception_note) <= 240) AND (exception_note !~ '[[:cntrl:]]'::text))),
    CONSTRAINT parcel_requests_exception_reason_check CHECK (((exception_reason IS NULL) OR (exception_reason = ANY (ARRAY['recipient_unavailable'::text, 'invalid_address'::text, 'recipient_refused'::text, 'damaged'::text, 'other'::text])))),
    CONSTRAINT parcel_requests_item_type_check CHECK (((item_type IS NULL) OR (item_type = ANY (ARRAY['documents'::text, 'food'::text, 'electronics'::text, 'clothing'::text, 'other'::text])))),
    CONSTRAINT parcel_requests_operator_note_check CHECK ((char_length(operator_note) <= 240)),
    CONSTRAINT parcel_requests_parcel_description_check CHECK (((parcel_description = btrim(parcel_description)) AND ((char_length(parcel_description) >= 1) AND (char_length(parcel_description) <= 200)) AND (parcel_description !~ '[[:cntrl:]]'::text))),
    CONSTRAINT parcel_requests_pickup_access_note_check CHECK (((pickup_access_note IS NULL) OR ((char_length(pickup_access_note) >= 1) AND (char_length(pickup_access_note) <= 160) AND (pickup_access_note !~ '[[:cntrl:]]'::text)))),
    CONSTRAINT parcel_requests_pickup_address_check CHECK (((pickup_address = btrim(pickup_address)) AND ((char_length(pickup_address) >= 1) AND (char_length(pickup_address) <= 240)) AND (pickup_address !~ '[[:cntrl:]]'::text))),
    CONSTRAINT parcel_requests_pickup_pin_check CHECK ((((pickup_latitude IS NULL) AND (pickup_longitude IS NULL)) OR ((pickup_latitude IS NOT NULL) AND (pickup_longitude IS NOT NULL) AND (pickup_latitude = pickup_latitude) AND (pickup_longitude = pickup_longitude) AND ((pickup_latitude >= ('-90'::integer)::double precision) AND (pickup_latitude <= (90)::double precision)) AND ((pickup_longitude >= ('-180'::integer)::double precision) AND (pickup_longitude <= (180)::double precision))))),
    CONSTRAINT parcel_requests_quote_currency_check CHECK (((quote_currency IS NULL) OR (quote_currency ~ '^[A-Z]{3}$'::text))),
    CONSTRAINT parcel_requests_quote_minor_check CHECK (((quote_minor IS NULL) OR (quote_minor >= 0))),
    CONSTRAINT parcel_requests_recipient_name_check CHECK (((recipient_name = btrim(recipient_name)) AND ((char_length(recipient_name) >= 1) AND (char_length(recipient_name) <= 100)) AND (recipient_name !~ '[[:cntrl:]]'::text))),
    CONSTRAINT parcel_requests_revision_check CHECK ((revision >= 1)),
    CONSTRAINT parcel_requests_size_class_check CHECK (((size_class IS NULL) OR (size_class = ANY (ARRAY['small'::text, 'medium'::text, 'large'::text, 'oversized'::text])))),
    CONSTRAINT parcel_requests_status_check CHECK ((status = ANY (ARRAY['requested'::text, 'quoted'::text, 'accepted'::text, 'in_transit'::text, 'exception'::text, 'delivered'::text, 'returned'::text, 'cancelled'::text]))),
    CONSTRAINT parcel_requests_weight_grams_check CHECK (((weight_grams IS NULL) OR ((weight_grams > 0) AND (weight_grams <= 500000))))
);

CREATE TABLE logistics.parcel_policy_versions (
    version bigint NOT NULL,
    request_id uuid NOT NULL,
    previous_version bigint NOT NULL,
    allowed_item_types text[] NOT NULL,
    allowed_size_classes text[] NOT NULL,
    max_weight_grams integer NOT NULL,
    return_reasons text[] NOT NULL,
    published_by bigint NOT NULL,
    published_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT parcel_policy_versions_allowed_item_types_check CHECK (((cardinality(allowed_item_types) > 0) AND (array_ndims(allowed_item_types) = 1) AND (array_position(allowed_item_types, NULL::text) IS NULL) AND (allowed_item_types <@ ARRAY['documents'::text, 'food'::text, 'electronics'::text, 'clothing'::text, 'other'::text]))),
    CONSTRAINT parcel_policy_versions_allowed_size_classes_check CHECK (((cardinality(allowed_size_classes) > 0) AND (array_ndims(allowed_size_classes) = 1) AND (array_position(allowed_size_classes, NULL::text) IS NULL) AND (allowed_size_classes <@ ARRAY['small'::text, 'medium'::text, 'large'::text, 'oversized'::text]))),
    CONSTRAINT parcel_policy_versions_max_weight_grams_check CHECK (((max_weight_grams >= 1) AND (max_weight_grams <= 500000))),
    CONSTRAINT parcel_policy_versions_previous_version_check CHECK (((previous_version >= 0) AND (previous_version <= '9007199254740991'::bigint))),
    CONSTRAINT parcel_policy_versions_request_id_check CHECK ((request_id <> '00000000-0000-0000-0000-000000000000'::uuid)),
    CONSTRAINT parcel_policy_versions_return_reasons_check CHECK ((((cardinality(return_reasons) = 0) OR (array_ndims(return_reasons) = 1)) AND (array_position(return_reasons, NULL::text) IS NULL) AND (return_reasons <@ ARRAY['recipient_unavailable'::text, 'invalid_address'::text, 'recipient_refused'::text, 'damaged'::text, 'other'::text]))),
    CONSTRAINT parcel_policy_versions_version_check CHECK (((version >= 1) AND (version <= '9007199254740991'::bigint)))
);

CREATE TABLE logistics.parcel_policy_head (
    singleton boolean DEFAULT true NOT NULL,
    version bigint,
    CONSTRAINT parcel_policy_head_singleton_check CHECK (singleton)
);

ALTER TABLE logistics.parcel_policy_versions ALTER COLUMN version ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME logistics.parcel_policy_versions_version_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

ALTER TABLE logistics.parcel_requests ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME logistics.parcel_requests_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

INSERT INTO logistics.parcel_policy_head (singleton, version) VALUES
	(true, NULL);
