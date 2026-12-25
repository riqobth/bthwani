-- +goose Up
-- Assisted global shopping schema (#91, specs/328-assisted-global-shopping).
-- Intentionally separate from parcel transport (logistics) and Store checkout (commerce).
CREATE SCHEMA shopping;
REVOKE ALL ON SCHEMA shopping FROM PUBLIC, scope_runtime;

CREATE TABLE shopping.grants (
    person_id bigint NOT NULL REFERENCES identity.people(id),
    capability text NOT NULL CHECK (capability IN ('sourcing_manage', 'hub_receive', 'group_assign')),
    granted_by bigint REFERENCES identity.people(id),
    granted_at timestamptz NOT NULL DEFAULT now(),
    revoked_at timestamptz,
    PRIMARY KEY (person_id, capability)
);
REVOKE ALL ON TABLE shopping.grants FROM PUBLIC, scope_runtime;

CREATE TABLE shopping.requests (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    customer_person_id bigint NOT NULL REFERENCES identity.people(id),
    product_url text NOT NULL CHECK (product_url ~ '^https?://' AND char_length(product_url) <= 2048),
    options_text text NOT NULL DEFAULT '' CHECK (char_length(options_text) <= 500),
    quantity bigint NOT NULL CHECK (quantity >= 1),
    state text NOT NULL DEFAULT 'draft' CHECK (state IN (
        'draft', 'quoted', 'accepted', 'purchasing', 'purchase_unknown',
        'purchased', 'received_hub', 'grouped_assigned', 'delivered', 'cancelled'
    )),
    accepted_quote_revision bigint CHECK (accepted_quote_revision IS NULL OR accepted_quote_revision >= 1),
    purchase_ref text CHECK (purchase_ref IS NULL OR char_length(purchase_ref) <= 128),
    local_group_id text CHECK (local_group_id IS NULL OR char_length(local_group_id) <= 128),
    assigned_captain_person_id bigint REFERENCES identity.people(id),
    revision bigint NOT NULL DEFAULT 1 CHECK (revision >= 1),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CHECK (state NOT IN ('grouped_assigned', 'delivered') OR (local_group_id IS NOT NULL AND assigned_captain_person_id IS NOT NULL))
);
CREATE INDEX shopping_requests_customer_idx ON shopping.requests (customer_person_id, id DESC);
CREATE INDEX shopping_requests_state_idx ON shopping.requests (state, id DESC);
REVOKE ALL ON TABLE shopping.requests FROM PUBLIC, scope_runtime;

CREATE TABLE shopping.quotes (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    request_id bigint NOT NULL REFERENCES shopping.requests(id),
    revision bigint NOT NULL CHECK (revision >= 1),
    currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
    product_minor bigint NOT NULL CHECK (product_minor > 0),
    international_ship_minor bigint NOT NULL DEFAULT 0 CHECK (international_ship_minor >= 0),
    duties_fees_minor bigint NOT NULL DEFAULT 0 CHECK (duties_fees_minor >= 0),
    local_delivery_minor bigint NOT NULL DEFAULT 0 CHECK (local_delivery_minor >= 0),
    expires_at timestamptz NOT NULL,
    accepted_at timestamptz,
    created_by bigint NOT NULL REFERENCES identity.people(id),
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (request_id, revision)
);
REVOKE ALL ON TABLE shopping.quotes FROM PUBLIC, scope_runtime;

CREATE TABLE shopping.purchase_attempts (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    request_id bigint NOT NULL REFERENCES shopping.requests(id),
    command_id uuid NOT NULL UNIQUE,
    status text NOT NULL CHECK (status IN ('pending', 'confirmed', 'failed', 'unknown')),
    external_ref text CHECK (external_ref IS NULL OR char_length(external_ref) <= 128),
    diagnostic_code text CHECK (diagnostic_code IS NULL OR char_length(diagnostic_code) <= 256),
    created_by bigint NOT NULL REFERENCES identity.people(id),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now()
);
REVOKE ALL ON TABLE shopping.purchase_attempts FROM PUBLIC, scope_runtime;

CREATE TABLE shopping.hub_receipts (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    request_id bigint NOT NULL UNIQUE REFERENCES shopping.requests(id),
    condition_note text NOT NULL DEFAULT '' CHECK (char_length(condition_note) <= 500),
    received_by bigint NOT NULL REFERENCES identity.people(id),
    received_at timestamptz NOT NULL DEFAULT now()
);
REVOKE ALL ON TABLE shopping.hub_receipts FROM PUBLIC, scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.has_grant(subject uuid, required_capability text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT EXISTS (
        SELECT FROM identity.identity_links l
        JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
        JOIN shopping.grants g ON g.person_id = l.person_id
          AND g.capability = required_capability
          AND g.revoked_at IS NULL
        WHERE l.provider_subject = subject
    );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.has_grant(uuid, text) FROM PUBLIC, scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION shopping.list_customer_requests(subject uuid, before_id bigint DEFAULT NULL)
RETURNS TABLE(
    id bigint,
    product_url text,
    options_text text,
    quantity bigint,
    state text,
    accepted_quote_revision bigint,
    revision bigint,
    created_at timestamptz,
    updated_at timestamptz
) LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT r.id, r.product_url, r.options_text, r.quantity, r.state,
           r.accepted_quote_revision, r.revision, r.created_at, r.updated_at
    FROM shopping.requests r
    JOIN identity.identity_links l ON l.person_id = r.customer_person_id
    WHERE l.provider_subject = subject
      AND (before_id IS NULL OR r.id < before_id)
    ORDER BY r.id DESC
    LIMIT 50;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.list_customer_requests(uuid, bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION shopping.list_customer_requests(uuid, bigint) TO scope_runtime;
