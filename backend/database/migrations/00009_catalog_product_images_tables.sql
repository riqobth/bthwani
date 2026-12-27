-- +goose Up

CREATE TABLE catalog.private_sku_image_events (
    id bigint NOT NULL,
    store_id bigint NOT NULL,
    item_id bigint NOT NULL,
    actor uuid NOT NULL,
    digest text NOT NULL,
    rights_reference text NOT NULL,
    rights_confirmed boolean NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL
);

CREATE TABLE catalog.shared_variant_images (
    variant_id bigint NOT NULL,
    content bytea,
    digest text,
    CONSTRAINT shared_variant_images_check CHECK ((((content IS NULL) AND (digest IS NULL)) OR ((content IS NOT NULL) AND (digest IS NOT NULL) AND ((octet_length(content) >= 16) AND (octet_length(content) <= 2097152)) AND (SUBSTRING(content FROM 1 FOR 3) = decode('ffd8ff'::text, 'hex'::text)) AND (digest = encode(sha256(content), 'hex'::text)))))
);

CREATE TABLE catalog.sku_images (
    sku_id uuid NOT NULL,
    store_id bigint NOT NULL,
    content bytea NOT NULL,
    digest text NOT NULL,
    CONSTRAINT sku_images_check CHECK ((digest = encode(sha256(content), 'hex'::text))),
    CONSTRAINT sku_images_content_check CHECK (((octet_length(content) >= 16) AND (octet_length(content) <= 2097152) AND (SUBSTRING(content FROM 1 FOR 3) = decode('ffd8ff'::text, 'hex'::text))))
);

ALTER TABLE catalog.private_sku_image_events ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME catalog.private_sku_image_events_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);
