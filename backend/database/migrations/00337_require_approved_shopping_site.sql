-- +goose Up
-- Site publication is a separately granted policy responsibility. The
-- provisional names introduced by 336 have no recorded approval.
CREATE TABLE shopping.site_publishers (
    person_id bigint PRIMARY KEY REFERENCES identity.people(id),
    active boolean NOT NULL DEFAULT true
);
CREATE TABLE shopping.site_revisions (
    site_id bigint NOT NULL REFERENCES shopping.sites(id),
    revision bigint NOT NULL CHECK (revision > 0),
    publisher_id bigint REFERENCES identity.people(id),
    origin text NOT NULL DEFAULT 'publisher',
    reason text,
    name text NOT NULL,
    domain text NOT NULL,
    active boolean NOT NULL,
    published_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (site_id, revision),
    CHECK ((origin='publisher' AND publisher_id IS NOT NULL AND reason IS NULL)
        OR (origin='migration' AND publisher_id IS NULL AND reason='unapproved_initial_site'))
);
REVOKE ALL ON shopping.site_publishers, shopping.site_revisions FROM PUBLIC, scope_runtime;

WITH withdrawn AS (
    UPDATE shopping.sites SET active=false, revision=revision+1 WHERE active
    RETURNING id, revision, name, domain, active
)
INSERT INTO shopping.site_revisions(site_id,revision,origin,reason,name,domain,active)
SELECT id,revision,'migration','unapproved_initial_site',name,domain,active FROM withdrawn;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION shopping.site_operator(subject uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT EXISTS (
        SELECT FROM identity.identity_links l
        JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
        JOIN shopping.site_publishers p ON p.person_id=l.person_id AND p.active
        WHERE l.provider_subject=subject
    );
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION shopping.lock_site_publisher(subject uuid) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint;
BEGIN
    SELECT l.person_id INTO actor
    FROM identity.identity_links l
    JOIN operators.operators o ON o.person_id=l.person_id AND o.state='active'
    JOIN shopping.site_publishers p ON p.person_id=l.person_id AND p.active
    WHERE l.provider_subject=subject
    FOR SHARE OF l, o, p;
    RETURN actor;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION shopping.save_site(subject uuid,target bigint,key uuid,expected bigint,n text,d text,enabled boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE s shopping.sites; prior shopping.site_revisions; actor bigint;
BEGIN
    actor:=shopping.lock_site_publisher(subject);
    IF actor IS NULL THEN RETURN NULL; END IF;
    IF n IS NULL OR char_length(n) NOT BETWEEN 1 AND 80 OR n<>btrim(n) OR n ~ '[[:cntrl:]]'
       OR d IS NULL OR char_length(d)>253
       OR d !~ '^[a-z0-9]+([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]+([a-z0-9-]*[a-z0-9])?)+$'
       OR enabled IS NULL THEN RETURN '400'::jsonb;
    END IF;
    PERFORM pg_advisory_xact_lock(hashtextextended('shopping.sites',0));
    IF target=0 THEN
        IF key IS NULL OR key='00000000-0000-0000-0000-000000000000' THEN RETURN '400'::jsonb; END IF;
        SELECT * INTO s FROM shopping.sites WHERE creation_key=key;
        IF FOUND THEN
            IF s.created_by IS DISTINCT FROM subject THEN RETURN '409'::jsonb; END IF;
            SELECT * INTO prior FROM shopping.site_revisions WHERE site_id=s.id AND revision=1;
            IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
            IF prior.publisher_id IS DISTINCT FROM actor OR (prior.name,prior.domain,prior.active) IS DISTINCT FROM (n,d,enabled) THEN
                RETURN '409'::jsonb;
            END IF;
            RETURN jsonb_build_object('id',prior.site_id,'name',prior.name,'domain',prior.domain,
                                      'active',prior.active,'revision',prior.revision::text);
        END IF;
        IF (SELECT count(*) FROM shopping.sites)>=100 THEN RETURN '409'::jsonb; END IF;
        INSERT INTO shopping.sites(name,domain,active,creation_key,created_by)
        VALUES(n,d,enabled,key,subject) RETURNING * INTO s;
    ELSE
        SELECT * INTO s FROM shopping.sites WHERE id=target FOR UPDATE;
        IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
        IF expected IS NULL OR expected<1 THEN RETURN '409'::jsonb; END IF;
        IF expected<>s.revision THEN
            IF expected<s.revision THEN
                SELECT * INTO prior FROM shopping.site_revisions WHERE site_id=s.id AND revision=expected+1;
                IF FOUND AND prior.publisher_id=actor AND (prior.name,prior.domain,prior.active) IS NOT DISTINCT FROM (n,d,enabled) THEN
                    RETURN jsonb_build_object('id',prior.site_id,'name',prior.name,'domain',prior.domain,
                                              'active',prior.active,'revision',prior.revision::text);
                END IF;
            END IF;
            RETURN '409'::jsonb;
        END IF;
        UPDATE shopping.sites SET name=n,domain=d,active=enabled,revision=revision+1
        WHERE id=target RETURNING * INTO s;
    END IF;
    INSERT INTO shopping.site_revisions(site_id,revision,publisher_id,name,domain,active)
    VALUES(s.id,s.revision,actor,s.name,s.domain,s.active);
    RETURN jsonb_build_object('id',s.id,'name',s.name,'domain',s.domain,'active',s.active,'revision',s.revision::text);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd

-- A configured site accepts its exact host and the conventional www alias.
-- Other hosts require their own explicitly published site entry.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION shopping.create_request_for_site(subject uuid,k uuid,u text,opts text,qty bigint,dest jsonb,site bigint)
RETURNS TABLE(id bigint,state text,revision bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE person bigint; s shopping.sites; prior shopping.requests; result record; host text;
BEGIN
    SELECT p.id INTO person FROM identity.identity_links l JOIN identity.people p ON p.id=l.person_id
    WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
    IF NOT FOUND THEN RAISE EXCEPTION 'Customer required' USING ERRCODE='42501'; END IF;
    SELECT * INTO s FROM shopping.sites WHERE shopping.sites.id=site FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Unknown site' USING ERRCODE='22023'; END IF;
    SELECT * INTO prior FROM shopping.requests WHERE customer_person_id=person AND creation_key=k;
    IF FOUND THEN
        IF prior.site_id IS DISTINCT FROM site THEN RAISE EXCEPTION 'Different site' USING ERRCODE='PT409'; END IF;
    ELSE
        host:=substring(lower(u) from '^https://([a-z0-9.-]+)(?:[/?#]|$)');
        IF NOT s.active OR host IS NULL OR host NOT IN (s.domain,'www.'||s.domain) THEN
            RAISE EXCEPTION 'Link does not match active site' USING ERRCODE='22023';
        END IF;
    END IF;
    SELECT * INTO result FROM shopping.create_request_with_destination(subject,k,u,opts,qty,dest);
    IF prior.id IS NULL THEN UPDATE shopping.requests SET site_id=site,site_name=s.name WHERE shopping.requests.id=result.id; END IF;
    RETURN QUERY SELECT result.id::bigint,result.state::text,result.revision::bigint;
END;
$$;
-- +goose StatementEnd

-- The site-aware entry point is the only runtime creation path.
REVOKE ALL ON FUNCTION shopping.create_request_with_destination(uuid,uuid,text,text,bigint,jsonb)
 FROM PUBLIC, scope_runtime;
REVOKE ALL ON FUNCTION shopping.site_operator(uuid), shopping.lock_site_publisher(uuid) FROM PUBLIC, scope_runtime;

-- +goose Down
-- Preserve requests and publication evidence.
