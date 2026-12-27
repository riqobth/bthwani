-- +goose Up
CREATE TABLE shopping.sites (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 name text NOT NULL CHECK(char_length(name) BETWEEN 1 AND 80 AND name=btrim(name)),
 domain text NOT NULL CHECK(domain ~ '^[a-z0-9]+([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]+([a-z0-9-]*[a-z0-9])?)+$' AND char_length(domain)<=253),
 active boolean NOT NULL DEFAULT true, revision bigint NOT NULL DEFAULT 1,
 creation_key uuid UNIQUE, created_by uuid, UNIQUE(domain)
);
REVOKE ALL ON shopping.sites FROM PUBLIC,scope_runtime;
INSERT INTO shopping.sites(name,domain) VALUES
 ('شي إن','shein.com'),('علي بابا','alibaba.com'),('نون','noon.com');
ALTER TABLE shopping.requests ADD COLUMN site_id bigint REFERENCES shopping.sites(id),
 ADD COLUMN site_name text;
-- +goose StatementBegin
CREATE FUNCTION shopping.site_operator(subject uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT EXISTS(SELECT FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
 WHERE l.provider_subject=subject AND o.state='active');
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION shopping.list_sites(subject uuid,include_inactive boolean) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF include_inactive AND NOT shopping.site_operator(subject) THEN RETURN NULL; END IF;
 RETURN coalesce((SELECT jsonb_agg(jsonb_build_object('id',id,'name',name,'domain',domain,'active',active,'revision',revision::text) ORDER BY id)
 FROM shopping.sites WHERE include_inactive OR active),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION shopping.save_site(subject uuid,target bigint,key uuid,expected bigint,n text,d text,enabled boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE s shopping.sites;
BEGIN
 IF NOT shopping.site_operator(subject) THEN RETURN NULL; END IF;
 IF n IS NULL OR char_length(n) NOT BETWEEN 1 AND 80 OR n<>btrim(n) OR n ~ '[[:cntrl:]]'
 OR d IS NULL OR char_length(d)>253 OR d !~ '^[a-z0-9]+([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]+([a-z0-9-]*[a-z0-9])?)+$'
 OR enabled IS NULL THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('shopping.sites',0));
 IF target=0 THEN
  IF key IS NULL OR key='00000000-0000-0000-0000-000000000000' THEN RETURN '400'::jsonb; END IF;
  SELECT * INTO s FROM shopping.sites WHERE creation_key=key;
  IF FOUND THEN
   IF s.created_by<>subject OR (s.name,s.domain,s.active) IS DISTINCT FROM (n,d,enabled) THEN RETURN '409'::jsonb; END IF;
  ELSE
   IF (SELECT count(*) FROM shopping.sites)>=100 THEN RETURN '409'::jsonb; END IF;
   INSERT INTO shopping.sites(name,domain,active,creation_key,created_by) VALUES(n,d,enabled,key,subject) RETURNING * INTO s;
  END IF;
 ELSE
  SELECT * INTO s FROM shopping.sites WHERE id=target FOR UPDATE;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  IF expected IS NULL OR expected<>s.revision THEN RETURN '409'::jsonb; END IF;
  UPDATE shopping.sites SET name=n,domain=d,active=enabled,revision=revision+1 WHERE id=target RETURNING * INTO s;
 END IF;
 RETURN jsonb_build_object('id',s.id,'name',s.name,'domain',s.domain,'active',s.active,'revision',s.revision::text);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION shopping.create_request_for_site(subject uuid,k uuid,u text,opts text,qty bigint,dest jsonb,site bigint)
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
  IF NOT s.active OR host IS NULL OR NOT (host=s.domain OR right(host,char_length(s.domain)+1)='.'||s.domain)
  THEN RAISE EXCEPTION 'Link does not match active site' USING ERRCODE='22023'; END IF;
 END IF;
 SELECT * INTO result FROM shopping.create_request_with_destination(subject,k,u,opts,qty,dest);
 IF prior.id IS NULL THEN UPDATE shopping.requests SET site_id=site,site_name=s.name WHERE shopping.requests.id=result.id; END IF;
 RETURN QUERY SELECT result.id::bigint,result.state::text,result.revision::bigint;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION shopping.request_site_name(subject uuid,target bigint) RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT r.site_name FROM shopping.requests r WHERE r.id=target AND
 (EXISTS(SELECT FROM identity.identity_links l WHERE l.provider_subject=subject AND l.person_id=r.customer_person_id)
 OR shopping.has_grant(subject,'sourcing_manage'));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION shopping.site_operator(uuid),shopping.list_sites(uuid,boolean),
 shopping.save_site(uuid,bigint,uuid,bigint,text,text,boolean),
 shopping.create_request_for_site(uuid,uuid,text,text,bigint,jsonb,bigint),shopping.request_site_name(uuid,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION shopping.list_sites(uuid,boolean),shopping.save_site(uuid,bigint,uuid,bigint,text,text,boolean),
 shopping.create_request_for_site(uuid,uuid,text,text,bigint,jsonb,bigint),shopping.request_site_name(uuid,bigint) TO scope_runtime;
-- +goose Down
-- Preserve request snapshots and site history.
