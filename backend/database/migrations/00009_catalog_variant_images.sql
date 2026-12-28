-- +goose Up


CREATE TABLE catalog.variant_images (
    variant_id bigint NOT NULL,
    content bytea,
    digest text,
    CONSTRAINT variant_images_check CHECK ((((content IS NULL) AND (digest IS NULL)) OR ((content IS NOT NULL) AND (digest IS NOT NULL) AND ((octet_length(content) >= 16) AND (octet_length(content) <= 2097152)) AND (SUBSTRING(content FROM 1 FOR 3) = decode('ffd8ff'::text, 'hex'::text)) AND (digest = encode(sha256(content), 'hex'::text)))))
);
