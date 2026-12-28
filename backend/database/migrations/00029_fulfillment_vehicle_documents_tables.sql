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

CREATE TABLE fulfillment.vehicle_assignment_document_reviewers (
    person_id bigint NOT NULL,
    active boolean DEFAULT true NOT NULL
);

ALTER TABLE fulfillment.assignment_documents ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME fulfillment.assignment_documents_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);
