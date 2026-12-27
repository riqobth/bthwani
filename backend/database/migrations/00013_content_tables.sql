-- +goose Up
CREATE TABLE content.banners (
    id bigint NOT NULL,
    title text NOT NULL,
    subtitle text DEFAULT ''::text NOT NULL,
    cta_label text DEFAULT ''::text NOT NULL,
    target_route text DEFAULT 'none'::text NOT NULL,
    tone text DEFAULT 'accent'::text NOT NULL,
    status text DEFAULT 'draft'::text NOT NULL,
    sort_order integer DEFAULT 100 NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    updated_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    starts_at timestamp with time zone,
    ends_at timestamp with time zone,
    CONSTRAINT banner_window_valid CHECK (((starts_at IS NULL) OR (ends_at IS NULL) OR (starts_at < ends_at))),
    CONSTRAINT banners_cta_label_check CHECK (((cta_label = btrim(cta_label)) AND (char_length(cta_label) <= 48) AND (cta_label !~ '[[:cntrl:]]'::text))),
    CONSTRAINT banners_revision_check CHECK ((revision >= 1)),
    CONSTRAINT banners_sort_order_check CHECK (((sort_order >= 0) AND (sort_order <= 10000))),
    CONSTRAINT banners_status_check CHECK ((status = ANY (ARRAY['draft'::text, 'published'::text, 'archived'::text]))),
    CONSTRAINT banners_subtitle_check CHECK (((subtitle = btrim(subtitle)) AND (char_length(subtitle) <= 240) AND (subtitle !~ '[[:cntrl:]]'::text))),
    CONSTRAINT banners_target_route_check CHECK (((target_route = ANY (ARRAY['none'::text, 'browse'::text, 'parcels'::text, 'rides'::text])) OR (target_route ~ '^store:[1-9][0-9]*$'::text))),
    CONSTRAINT banners_title_check CHECK (((title = btrim(title)) AND ((char_length(title) >= 1) AND (char_length(title) <= 120)) AND (title !~ '[[:cntrl:]]'::text))),
    CONSTRAINT banners_tone_check CHECK ((tone = ANY (ARRAY['accent'::text, 'highlight'::text, 'success'::text, 'info'::text])))
);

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

ALTER TABLE content.banners ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME content.banners_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);
