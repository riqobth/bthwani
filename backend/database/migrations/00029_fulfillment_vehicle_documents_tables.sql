-- +goose Up

CREATE TABLE fulfillment.assignment_documents (
    id bigint NOT NULL,
    captain_person_id bigint NOT NULL,
    vehicle_id bigint,
    identity_revision bigint,
    doc_type text NOT NULL,
    doc_number text NOT NULL,
    expires_on date,
    state text DEFAULT 'pending'::text NOT NULL,
    review_note text,
    reviewed_by bigint,
    revision bigint DEFAULT 1 NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT assignment_documents_check CHECK (((vehicle_id IS NULL) = (identity_revision IS NULL))),
    CONSTRAINT assignment_documents_check1 CHECK (((doc_type = 'driver_license'::text) OR (vehicle_id IS NOT NULL))),
    CONSTRAINT assignment_documents_check2 CHECK (((state <> 'pending'::text) OR (review_note IS NULL))),
    CONSTRAINT assignment_documents_check3 CHECK (((state <> 'rejected'::text) OR (review_note IS NOT NULL))),
    CONSTRAINT assignment_documents_doc_number_check CHECK (((doc_number = btrim(doc_number)) AND ((char_length(doc_number) >= 1) AND (char_length(doc_number) <= 64)) AND (doc_number !~ '[[:cntrl:]]'::text))),
    CONSTRAINT assignment_documents_doc_type_check CHECK ((doc_type = ANY (ARRAY['driver_license'::text, 'vehicle_registration'::text, 'insurance'::text]))),
    CONSTRAINT assignment_documents_identity_revision_check CHECK (((identity_revision IS NULL) OR (identity_revision > 0))),
    CONSTRAINT assignment_documents_review_note_check CHECK (((review_note IS NULL) OR ((char_length(review_note) >= 1) AND (char_length(review_note) <= 240) AND (review_note !~ '[[:cntrl:]]'::text)))),
    CONSTRAINT assignment_documents_revision_check CHECK ((revision > 0)),
    CONSTRAINT assignment_documents_state_check CHECK ((state = ANY (ARRAY['pending'::text, 'verified'::text, 'rejected'::text])))
);

CREATE TABLE fulfillment.captain_vehicle_documents (
    captain_person_id bigint NOT NULL,
    doc_type text NOT NULL,
    document_number text NOT NULL,
    expires_on date,
    verification_state text DEFAULT 'pending'::text NOT NULL,
    review_note text DEFAULT ''::text NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT captain_vehicle_documents_doc_type_check CHECK ((doc_type = ANY (ARRAY['driver_license'::text, 'vehicle_registration'::text, 'insurance'::text]))),
    CONSTRAINT captain_vehicle_documents_document_number_check CHECK (((document_number = btrim(document_number)) AND ((char_length(document_number) >= 1) AND (char_length(document_number) <= 64)) AND (document_number !~ '[[:cntrl:]]'::text))),
    CONSTRAINT captain_vehicle_documents_review_note_check CHECK ((char_length(review_note) <= 240)),
    CONSTRAINT captain_vehicle_documents_revision_check CHECK ((revision >= 1)),
    CONSTRAINT captain_vehicle_documents_verification_state_check CHECK ((verification_state = ANY (ARRAY['pending'::text, 'verified'::text, 'rejected'::text])))
);

CREATE TABLE fulfillment.vehicle_assignment_document_reviewers (
    person_id bigint NOT NULL,
    active boolean DEFAULT true NOT NULL
);

CREATE TABLE fulfillment.vehicle_document_review_history (
    id bigint NOT NULL,
    captain_person_id bigint NOT NULL,
    doc_type text NOT NULL,
    previous_state text NOT NULL,
    previous_note text NOT NULL,
    previous_revision bigint NOT NULL,
    vehicle_revision bigint NOT NULL,
    reason text NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT vehicle_document_review_history_doc_type_check CHECK ((doc_type = ANY (ARRAY['vehicle_registration'::text, 'insurance'::text]))),
    CONSTRAINT vehicle_document_review_history_previous_state_check CHECK ((previous_state = ANY (ARRAY['pending'::text, 'verified'::text, 'rejected'::text]))),
    CONSTRAINT vehicle_document_review_history_reason_check CHECK ((reason = ANY (ARRAY['unbound_review'::text, 'vehicle_changed'::text])))
);

ALTER TABLE fulfillment.assignment_documents ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME fulfillment.assignment_documents_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

ALTER TABLE fulfillment.vehicle_document_review_history ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME fulfillment.vehicle_document_review_history_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);
