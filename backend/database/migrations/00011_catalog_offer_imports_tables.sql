-- +goose Up

CREATE TABLE catalog.offer_import_jobs (
    id uuid NOT NULL,
    store_id bigint NOT NULL,
    created_by uuid NOT NULL,
    commands jsonb NOT NULL,
    next_index integer DEFAULT 0 NOT NULL,
    rejection integer,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    closed_at timestamp with time zone,
    receipts jsonb DEFAULT '[]'::jsonb NOT NULL,
    CONSTRAINT offer_import_jobs_check CHECK (((next_index >= 0) AND (next_index <= jsonb_array_length(commands)))),
    CONSTRAINT offer_import_jobs_commands_check CHECK (((jsonb_typeof(commands) = 'array'::text) AND ((jsonb_array_length(commands) >= 1) AND (jsonb_array_length(commands) <= 100)))),
    CONSTRAINT offer_import_jobs_receipts_check CHECK ((jsonb_typeof(receipts) = 'array'::text)),
    CONSTRAINT offer_import_jobs_rejection_check CHECK (((rejection IS NULL) OR (rejection = ANY (ARRAY[400, 404, 409]))))
);
