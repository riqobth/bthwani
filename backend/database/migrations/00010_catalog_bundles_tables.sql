-- +goose Up

CREATE TABLE catalog.bundle_publication_commands (
    store_id bigint NOT NULL,
    request_id uuid NOT NULL,
    recipe_id uuid NOT NULL,
    expected_revision integer NOT NULL,
    published boolean NOT NULL,
    resulting_revision integer NOT NULL,
    CONSTRAINT bundle_publication_commands_expected_revision_check CHECK ((expected_revision >= 0)),
    CONSTRAINT bundle_publication_commands_resulting_revision_check CHECK ((resulting_revision > 0))
);

CREATE TABLE catalog.bundle_publications (
    recipe_id uuid NOT NULL,
    store_id bigint NOT NULL,
    published boolean NOT NULL,
    revision integer NOT NULL,
    CONSTRAINT bundle_publications_revision_check CHECK ((revision > 0))
);

CREATE TABLE catalog.bundle_recipe_components (
    recipe_id uuid NOT NULL,
    store_id bigint NOT NULL,
    item_id bigint NOT NULL,
    quantity integer NOT NULL,
    CONSTRAINT bundle_recipe_components_quantity_check CHECK (((quantity >= 1) AND (quantity <= 10000)))
);

CREATE TABLE catalog.bundle_recipes (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    store_id bigint NOT NULL,
    request_id uuid NOT NULL,
    name text NOT NULL,
    CONSTRAINT bundle_recipes_name_check CHECK (((char_length(name) >= 1) AND (char_length(name) <= 120) AND (name = btrim(name)) AND (name !~ '[[:cntrl:]]'::text))),
    CONSTRAINT bundle_recipes_request_id_check CHECK ((request_id <> '00000000-0000-0000-0000-000000000000'::uuid))
);
