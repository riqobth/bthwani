-- +goose Up
CREATE TABLE content.banner_image_history (
    banner_id bigint NOT NULL,
    banner_revision bigint NOT NULL,
    image bytea NOT NULL,
    digest text NOT NULL,
    alt text NOT NULL,
    rights_reference text NOT NULL,
    actor uuid NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT banner_image_history_check CHECK ((((octet_length(image) = 0) AND (digest = ''::text) AND (alt = ''::text) AND (rights_reference = ''::text)) OR ((octet_length(image) >= 16) AND (octet_length(image) <= 2097152) AND (SUBSTRING(image FROM 1 FOR 3) = decode('ffd8ff'::text, 'hex'::text)) AND (digest = encode(sha256(image), 'hex'::text)) AND ((char_length(alt) >= 1) AND (char_length(alt) <= 240)) AND (alt = btrim(alt)) AND (alt !~ '[[:cntrl:]]'::text) AND ((char_length(rights_reference) >= 1) AND (char_length(rights_reference) <= 240)) AND (rights_reference = btrim(rights_reference)) AND (rights_reference !~ '[[:cntrl:]]'::text))))
);

ALTER TABLE content.banners ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME content.banners_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE content.category_icons (
    digest text NOT NULL,
    image bytea NOT NULL,
    label text NOT NULL,
    rights_reference text NOT NULL,
    actor uuid NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT category_icons_check CHECK ((digest = encode(sha256(image), 'hex'::text))),
    CONSTRAINT category_icons_digest_check CHECK ((digest ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT category_icons_image_check CHECK (((octet_length(image) >= 16) AND (octet_length(image) <= 1100000) AND (SUBSTRING(image FROM 1 FOR 8) = decode('89504e470d0a1a0a'::text, 'hex'::text)))),
    CONSTRAINT category_icons_label_check CHECK (((char_length(label) >= 1) AND (char_length(label) <= 80) AND (label = btrim(label)) AND (label !~ '[[:cntrl:]]'::text))),
    CONSTRAINT category_icons_rights_reference_check CHECK (((char_length(rights_reference) >= 1) AND (char_length(rights_reference) <= 240) AND (rights_reference = btrim(rights_reference)) AND (rights_reference !~ '[[:cntrl:]]'::text)))
);
