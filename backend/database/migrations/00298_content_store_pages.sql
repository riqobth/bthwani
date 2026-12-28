-- +goose Up
CREATE TABLE content.store_page_events (
 store_id bigint NOT NULL REFERENCES merchants.stores(id),
 kind text NOT NULL CHECK(kind IN ('about','returns','warranty','faq','privacy','terms')),
 revision bigint NOT NULL CHECK(revision BETWEEN 1 AND 9007199254740991),
 request_id uuid NOT NULL,
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 expected_revision bigint NOT NULL CHECK(expected_revision=revision-1),
 status text NOT NULL CHECK(status IN ('published','withdrawn')),
 arabic text NOT NULL,
 english text NOT NULL,
 effective_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(store_id,kind,revision),
 UNIQUE(store_id,request_id),
 CHECK ((status='published' AND char_length(arabic) BETWEEN 1 AND 8000
          AND char_length(english)<=8000 AND arabic=btrim(arabic) AND english=btrim(english))
        OR (status='withdrawn' AND arabic='' AND english=''))
);

-- +goose StatementBegin
CREATE FUNCTION content.store_page_json(e content.store_page_events) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('storeId',e.store_id,'kind',e.kind,'revision',e.revision,
  'status',e.status,'arabic',e.arabic,'english',e.english,'effectiveAt',e.effective_at);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.store_page_json(e content.store_page_events) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION content.store_pages(subject uuid,target bigint,public_only boolean) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result jsonb;
BEGIN
 IF public_only THEN
  IF NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=target) THEN RETURN '404'::jsonb; END IF;
 ELSE
  IF identity.store_owner_person_id(subject,target) IS NULL THEN RETURN '404'::jsonb; END IF;
 END IF;
 SELECT coalesce(jsonb_agg(content.store_page_json(e) ORDER BY e.kind),'[]'::jsonb) INTO result
 FROM (SELECT DISTINCT ON (kind) * FROM content.store_page_events WHERE store_id=target ORDER BY kind,revision DESC) e
 WHERE NOT public_only OR e.status='published';
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.store_pages(subject uuid,target bigint,public_only boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION content.store_pages(subject uuid,target bigint,public_only boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION content.store_page_history(subject uuid,target bigint,page_kind text,before_revision bigint) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result jsonb;
BEGIN
 IF identity.store_owner_person_id(subject,target) IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT coalesce(jsonb_agg(content.store_page_json(e) ORDER BY e.revision DESC),'[]'::jsonb) INTO result
 FROM (SELECT * FROM content.store_page_events WHERE store_id=target AND kind=page_kind
  AND (before_revision=0 OR revision<before_revision) ORDER BY revision DESC LIMIT 50) e;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.store_page_history(subject uuid,target bigint,page_kind text,before_revision bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION content.store_page_history(subject uuid,target bigint,page_kind text,before_revision bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION content.change_store_page(subject uuid,target bigint,page_kind text,expected bigint,request_key uuid,new_status text,ar text,en text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; prior content.store_page_events%ROWTYPE; current_revision bigint;
BEGIN
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
  OR expected IS NULL OR expected<0 OR expected>=9007199254740991
  OR page_kind IS NULL OR page_kind NOT IN ('about','returns','warranty','faq','privacy','terms')
  OR new_status IS NULL OR new_status NOT IN ('published','withdrawn') OR ar IS NULL OR en IS NULL
  OR (new_status='published' AND (char_length(ar) NOT BETWEEN 1 AND 8000 OR char_length(en)>8000
      OR ar<>btrim(ar,E' \n\r\t') OR en<>btrim(en,E' \n\r\t')
      OR translate(ar,chr(10),'') ~ '[[:cntrl:]]' OR translate(en,chr(10),'') ~ '[[:cntrl:]]'))
  OR (new_status='withdrawn' AND (ar<>'' OR en<>''))
 THEN RETURN '400'::jsonb; END IF;
 actor:=identity.lock_store_owner(subject,target);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 -- A single Store lock also serializes first publication and request IDs across page kinds.
 PERFORM pg_advisory_xact_lock(hashtextextended('content.store-pages:'||target::text,0));
 SELECT * INTO prior FROM content.store_page_events WHERE store_id=target AND request_id=request_key;
 IF FOUND THEN
  IF prior.actor_id<>actor OR prior.kind<>page_kind OR prior.expected_revision<>expected
   OR prior.status<>new_status OR prior.arabic<>ar OR prior.english<>en THEN RETURN '409'::jsonb; END IF;
  RETURN content.store_page_json(prior);
 END IF;
 SELECT coalesce(max(revision),0) INTO current_revision FROM content.store_page_events
  WHERE store_id=target AND kind=page_kind;
 IF current_revision<>expected THEN RETURN '409'::jsonb; END IF;
 IF new_status='withdrawn' AND NOT EXISTS(SELECT FROM content.store_page_events
  WHERE store_id=target AND kind=page_kind AND revision=current_revision AND status='published')
 THEN RETURN '409'::jsonb; END IF;
 INSERT INTO content.store_page_events(store_id,kind,revision,request_id,actor_id,expected_revision,status,arabic,english)
 VALUES(target,page_kind,current_revision+1,request_key,actor,expected,new_status,ar,en) RETURNING * INTO prior;
 RETURN content.store_page_json(prior);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION content.change_store_page(subject uuid,target bigint,page_kind text,expected bigint,request_key uuid,new_status text,ar text,en text) FROM PUBLIC;
GRANT ALL ON FUNCTION content.change_store_page(subject uuid,target bigint,page_kind text,expected bigint,request_key uuid,new_status text,ar text,en text) TO scope_runtime;
