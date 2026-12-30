-- +goose Up
CREATE TABLE promotions.loyalty_program_revisions (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    program_scope text NOT NULL CHECK (program_scope IN ('platform', 'store')),
    store_id bigint REFERENCES merchants.stores(id),
    revision bigint NOT NULL CHECK (revision > 0),
    active boolean NOT NULL,
    currency text NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
    points_per_unit bigint NOT NULL CHECK (points_per_unit BETWEEN 1 AND 9007199254740991),
    eligible_minor_per_unit bigint NOT NULL CHECK (eligible_minor_per_unit BETWEEN 1 AND 9007199254740991),
    funding_party text NOT NULL CHECK (funding_party IN ('platform', 'store')),
    eligible_store_ids bigint[] NOT NULL,
    request_id uuid NOT NULL UNIQUE,
    actor_person_id bigint NOT NULL CHECK (actor_person_id > 0),
    created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    CHECK ((program_scope = 'platform' AND store_id IS NULL AND funding_party = 'platform')
        OR (program_scope = 'store' AND store_id IS NOT NULL AND funding_party = 'store')),
    CHECK (cardinality(eligible_store_ids) > 0),
    CHECK (program_scope <> 'store' OR eligible_store_ids = ARRAY[store_id])
);
CREATE UNIQUE INDEX loyalty_program_revision_key ON promotions.loyalty_program_revisions
    (program_scope, (coalesce(store_id, 0)), revision);

-- +goose StatementBegin
CREATE FUNCTION promotions.loyalty_program_json(p promotions.loyalty_program_revisions) RETURNS jsonb
    LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
    SELECT jsonb_build_object('id', p.id, 'programScope', p.program_scope, 'storeId', p.store_id,
        'revision', p.revision, 'active', p.active, 'currency', p.currency,
        'pointsPerUnit', p.points_per_unit, 'eligibleMinorPerUnit', p.eligible_minor_per_unit,
        'fundingParty', p.funding_party, 'eligibleStoreIds', p.eligible_store_ids,
        'requestId', p.request_id, 'createdAt', p.created_at);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.loyalty_program_json(p promotions.loyalty_program_revisions) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.loyalty_program_actor(subject uuid, p_scope text, p_store bigint) RETURNS bigint
    LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint;
BEGIN
    IF p_scope IS NULL OR p_scope NOT IN ('platform', 'store')
       OR (p_scope = 'platform' AND p_store IS NOT NULL)
       OR (p_scope = 'store' AND (p_store IS NULL OR p_store NOT BETWEEN 1 AND 9007199254740991)) THEN
        RAISE EXCEPTION 'invalid loyalty program scope' USING ERRCODE = '22023';
    END IF;
    IF p_scope = 'platform' THEN
        SELECT l.person_id INTO actor FROM identity.identity_links l
        JOIN operators.operators o ON o.person_id = l.person_id AND o.state = 'active'
        WHERE l.provider_subject = subject FOR SHARE OF l, o;
    ELSE
        SELECT m.person_id INTO actor FROM merchants.store_owners so
        JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
        JOIN identity.identity_links l ON l.person_id = m.person_id
        JOIN identity.store_access_grants g ON g.person_id = m.person_id AND g.store_id = so.store_id AND g.revoked_at IS NULL
        WHERE so.store_id = p_store AND l.provider_subject = subject
        FOR SHARE OF so, m, l, g;
    END IF;
    IF actor IS NULL THEN
        RAISE EXCEPTION 'loyalty program access denied' USING ERRCODE = '42501';
    END IF;
    RETURN actor;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.loyalty_program_actor(subject uuid, p_scope text, p_store bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION promotions.read_loyalty_program(subject uuid, p_scope text, p_store bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE p promotions.loyalty_program_revisions;
BEGIN
    PERFORM promotions.loyalty_program_actor(subject, p_scope, p_store);
    SELECT * INTO p FROM promotions.loyalty_program_revisions
    WHERE program_scope = p_scope AND store_id IS NOT DISTINCT FROM p_store
    ORDER BY revision DESC LIMIT 1;
    IF NOT FOUND THEN RETURN NULL; END IF;
    RETURN promotions.loyalty_program_json(p);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.read_loyalty_program(subject uuid, p_scope text, p_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.read_loyalty_program(subject uuid, p_scope text, p_store bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION promotions.write_loyalty_program(subject uuid, request_key uuid, p_scope text, p_store bigint, expected_revision bigint, p_active boolean, p_currency text, p_points bigint, p_minor bigint, p_eligible bigint[], p_funding text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE
    actor bigint;
    current_revision bigint;
    p promotions.loyalty_program_revisions;
    eligible bigint[];
BEGIN
    actor := promotions.loyalty_program_actor(subject, p_scope, p_store);
    IF request_key IS NULL OR request_key = '00000000-0000-0000-0000-000000000000'::uuid
       OR expected_revision IS NULL OR expected_revision NOT BETWEEN 0 AND 9007199254740990
       OR p_active IS NULL OR p_currency IS NULL OR p_currency !~ '^[A-Z]{3}$'
       OR p_points IS NULL OR p_points NOT BETWEEN 1 AND 9007199254740991
       OR p_minor IS NULL OR p_minor NOT BETWEEN 1 AND 9007199254740991
       OR p_funding IS NULL OR p_funding NOT IN ('platform', 'store') OR p_funding <> p_scope
       OR p_eligible IS NULL OR cardinality(p_eligible) = 0 OR cardinality(p_eligible) > 1000
       OR EXISTS (SELECT 1 FROM unnest(p_eligible) x(id) WHERE x.id IS NULL OR x.id NOT BETWEEN 1 AND 9007199254740991)
       OR (SELECT count(DISTINCT x.id) FROM unnest(p_eligible) x(id)) <> cardinality(p_eligible)
       OR (p_scope = 'store' AND p_eligible <> ARRAY[p_store]) THEN
        RAISE EXCEPTION 'invalid loyalty program terms' USING ERRCODE = '22023';
    END IF;
    eligible := ARRAY(SELECT x.id FROM unnest(p_eligible) x(id) ORDER BY x.id);
    PERFORM pg_advisory_xact_lock(hashtextextended('promotions:loyalty-program-request:' || request_key::text, 0));
    SELECT * INTO p FROM promotions.loyalty_program_revisions WHERE request_id = request_key;
    IF FOUND THEN
        IF p.actor_person_id <> actor OR p.program_scope <> p_scope OR p.store_id IS DISTINCT FROM p_store
           OR p.revision <> expected_revision + 1 OR p.active <> p_active OR p.currency <> p_currency
           OR p.points_per_unit <> p_points OR p.eligible_minor_per_unit <> p_minor
           OR p.eligible_store_ids <> eligible OR p.funding_party <> p_funding THEN
            RAISE EXCEPTION 'loyalty program request conflict' USING ERRCODE = '40001';
        END IF;
        RETURN promotions.loyalty_program_json(p);
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('promotions:loyalty-program:' || p_scope || ':' || coalesce(p_store, 0)::text, 0));
    SELECT * INTO p FROM promotions.loyalty_program_revisions
    WHERE program_scope = p_scope AND store_id IS NOT DISTINCT FROM p_store
    ORDER BY revision DESC LIMIT 1;
    current_revision := coalesce(p.revision, 0);
    IF current_revision <> expected_revision THEN
        RAISE EXCEPTION 'loyalty program revision conflict' USING ERRCODE = '40001';
    END IF;
    -- Existing rules can always be stopped after a Store is unpublished.
    IF EXISTS (SELECT 1 FROM unnest(eligible) x(id) LEFT JOIN merchants.published_stores s ON s.id = x.id WHERE s.id IS NULL)
       AND (p_active OR p.id IS NULL OR p.eligible_store_ids IS DISTINCT FROM eligible) THEN
        RAISE EXCEPTION 'eligible Store is not published' USING ERRCODE = '22023';
    END IF;
    INSERT INTO promotions.loyalty_program_revisions
        (program_scope, store_id, revision, active, currency, points_per_unit, eligible_minor_per_unit,
         funding_party, eligible_store_ids, request_id, actor_person_id)
    VALUES (p_scope, p_store, current_revision + 1, p_active, p_currency, p_points, p_minor,
         p_funding, eligible, request_key, actor)
    RETURNING * INTO p;
    RETURN promotions.loyalty_program_json(p);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION promotions.write_loyalty_program(subject uuid, request_key uuid, p_scope text, p_store bigint, expected_revision bigint, p_active boolean, p_currency text, p_points bigint, p_minor bigint, p_eligible bigint[], p_funding text) FROM PUBLIC;
GRANT ALL ON FUNCTION promotions.write_loyalty_program(subject uuid, request_key uuid, p_scope text, p_store bigint, expected_revision bigint, p_active boolean, p_currency text, p_points bigint, p_minor bigint, p_eligible bigint[], p_funding text) TO scope_runtime;
