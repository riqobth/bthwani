-- +goose Up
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
