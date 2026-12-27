-- +goose Up
CREATE TABLE appearance.applications (
    app text NOT NULL,
    revision bigint DEFAULT 0 NOT NULL,
    draft jsonb,
    published jsonb,
    published_revision bigint,
    CONSTRAINT applications_app_check CHECK ((app = ANY (ARRAY['customer'::text, 'merchant'::text, 'captain'::text, 'operator'::text, 'stores'::text]))),
    CONSTRAINT applications_revision_check CHECK ((revision >= 0))
);

CREATE TABLE appearance.personal (
    person_id bigint NOT NULL,
    revision bigint NOT NULL,
    accent text,
    CONSTRAINT personal_revision_check CHECK ((revision > 0))
);

CREATE TABLE appearance.publications (
    app text NOT NULL,
    revision bigint NOT NULL,
    value jsonb NOT NULL,
    actor bigint NOT NULL,
    published_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT publications_revision_check CHECK ((revision > 0))
);

INSERT INTO appearance.applications (app, revision, draft, published, published_revision) VALUES
	('customer', 0, NULL, NULL, NULL),
	('merchant', 0, NULL, NULL, NULL),
	('captain', 0, NULL, NULL, NULL),
	('operator', 0, NULL, NULL, NULL),
	('stores', 0, NULL, NULL, NULL);
