-- +goose Up
-- Store images are immutable. Only the current published snapshot is public.
CREATE TABLE merchants.store_media_assets (
 store_id bigint NOT NULL REFERENCES merchants.store_owners(store_id),
 kind text NOT NULL CHECK(kind IN ('logo','cover')),
 digest text NOT NULL CHECK(digest ~ '^[0-9a-f]{64}$'),
 image bytea NOT NULL CHECK(octet_length(image) BETWEEN 16 AND 2097152),
 PRIMARY KEY(store_id,kind,digest),
 CHECK(digest=encode(sha256(image),'hex')),
 CHECK((kind='logo' AND octet_length(image)<=1100000 AND substring(image from 1 for 8)=decode('89504e470d0a1a0a','hex'))
    OR (kind='cover' AND substring(image from 1 for 3)=decode('ffd8ff','hex')))
);
CREATE TABLE merchants.store_media (
 store_id bigint PRIMARY KEY REFERENCES merchants.store_owners(store_id),
 revision bigint NOT NULL CHECK(revision>0),
 draft jsonb NOT NULL,
 state text NOT NULL CHECK(state IN ('draft','submitted','published')),
 published_revision bigint
);
CREATE TABLE merchants.store_media_publications (
 store_id bigint NOT NULL REFERENCES merchants.store_media(store_id),
 revision bigint NOT NULL CHECK(revision>0),
 media jsonb NOT NULL,
 actor bigint NOT NULL REFERENCES identity.people(id),
 published_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(store_id,revision)
);
ALTER TABLE merchants.store_media ADD FOREIGN KEY(store_id,published_revision)
 REFERENCES merchants.store_media_publications(store_id,revision);
REVOKE ALL ON merchants.store_media_assets,merchants.store_media,merchants.store_media_publications FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.store_media_preview(target bigint, value jsonb) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT jsonb_object_agg(k, CASE WHEN value->k IS NULL OR value->k='null'::jsonb THEN 'null'::jsonb
  ELSE (value->k)||jsonb_build_object('preview',replace(encode(a.image,'base64'),E'\n','')) END)
 FROM unnest(ARRAY['logo','cover']) k
 LEFT JOIN merchants.store_media_assets a ON a.store_id=target AND a.kind=k AND a.digest=value->k->>'digest'
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION merchants.read_store_media(subject uuid,target bigint,operator_mode boolean) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb;
BEGIN
 IF merchants.appearance_access(subject,target,operator_mode) IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT jsonb_build_object('revision',coalesce(m.revision,0)::text,'state',coalesce(m.state,'draft'),
  'draft',merchants.store_media_preview(target,coalesce(m.draft,'{"logo":null,"cover":null}'::jsonb)),
  'publishedRevision',m.published_revision::text,'history',coalesce((
   SELECT jsonb_agg(p.revision::text ORDER BY p.revision DESC) FROM merchants.store_media_publications p
   WHERE p.store_id=target),'[]'::jsonb)) INTO result
 FROM (SELECT 1) seed LEFT JOIN merchants.store_media m ON m.store_id=target;
 RETURN result;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION merchants.change_store_media(subject uuid,target bigint,operator_mode boolean,
 expected bigint,command text,value jsonb,image bytea,restore bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; m merchants.store_media%ROWTYPE; chosen jsonb; v_kind text; d text; v_alt text; rights text; next_revision bigint;
BEGIN
 actor:=merchants.appearance_access(subject,target,operator_mode);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM merchants.store_owners WHERE store_id=target FOR UPDATE;
 SELECT * INTO m FROM merchants.store_media WHERE store_id=target;
 IF expected IS NULL OR expected<0 THEN RETURN '400'::jsonb; END IF;
 IF coalesce(m.revision,0)<>expected OR expected=9223372036854775807 THEN RETURN '409'::jsonb; END IF;
 next_revision:=expected+1;
 chosen:=coalesce(m.draft,'{"logo":null,"cover":null}'::jsonb);
 IF command='upload' THEN
  v_kind:=value->>'kind'; v_alt:=value->>'alt'; rights:=value->>'rightsReference';
  IF value IS NULL OR jsonb_typeof(value)<>'object' OR (SELECT count(*) FROM jsonb_object_keys(value))<>4
   OR v_kind IS NULL OR v_kind NOT IN ('logo','cover') OR value->'rightsConfirmed' IS DISTINCT FROM 'true'::jsonb
   OR v_alt IS NULL OR char_length(v_alt) NOT BETWEEN 1 AND 120 OR v_alt<>btrim(v_alt) OR v_alt ~ '[[:cntrl:]]'
   OR rights IS NULL OR char_length(rights) NOT BETWEEN 1 AND 240 OR rights<>btrim(rights) OR rights ~ '[[:cntrl:]]'
   OR image IS NULL OR octet_length(image) NOT BETWEEN 16 AND 2097152 OR restore IS NOT NULL
   OR (v_kind='logo' AND (octet_length(image)>1100000 OR substring(image from 1 for 8)<>decode('89504e470d0a1a0a','hex')))
   OR (v_kind='cover' AND substring(image from 1 for 3)<>decode('ffd8ff','hex')) THEN RETURN '400'::jsonb; END IF;
  d:=encode(sha256(image),'hex');
  IF NOT EXISTS(SELECT FROM merchants.store_media_assets a WHERE a.store_id=target AND a.kind=v_kind AND a.digest=d)
   AND (SELECT count(*) FROM merchants.store_media_assets a WHERE a.store_id=target)>=200 THEN RETURN '409'::jsonb; END IF;
  INSERT INTO merchants.store_media_assets(store_id,kind,digest,image) VALUES(target,v_kind,d,image) ON CONFLICT DO NOTHING;
  chosen:=jsonb_set(chosen,ARRAY[v_kind],jsonb_build_object('digest',d,'alt',v_alt,'rightsReference',rights));
 ELSIF command='remove' THEN
  v_kind:=value->>'kind';
  IF value IS NULL OR jsonb_typeof(value)<>'object' OR (SELECT count(*) FROM jsonb_object_keys(value))<>1
   OR v_kind IS NULL OR v_kind NOT IN ('logo','cover') OR image IS NOT NULL OR restore IS NOT NULL THEN RETURN '400'::jsonb; END IF;
  chosen:=jsonb_set(chosen,ARRAY[v_kind],'null'::jsonb);
 ELSIF command IN ('submit','publish','return') THEN
  IF value IS NOT NULL OR image IS NOT NULL OR restore IS NOT NULL THEN RETURN '400'::jsonb; END IF;
  IF m.revision IS NULL OR (command='submit' AND m.state<>'draft') OR
   (command IN ('publish','return') AND (NOT operator_mode OR m.state<>'submitted')) THEN RETURN '409'::jsonb; END IF;
 ELSIF command='restore' THEN
  IF NOT operator_mode OR value IS NOT NULL OR image IS NOT NULL OR restore IS NULL THEN RETURN '400'::jsonb; END IF;
  SELECT p.media INTO chosen FROM merchants.store_media_publications p WHERE p.store_id=target AND p.revision=restore;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 ELSE RETURN '400'::jsonb;
 END IF;
 INSERT INTO merchants.store_media(store_id,revision,draft,state) VALUES(target,next_revision,chosen,
  CASE command WHEN 'submit' THEN 'submitted' WHEN 'publish' THEN 'published' WHEN 'restore' THEN 'published' ELSE 'draft' END)
 ON CONFLICT(store_id) DO UPDATE SET revision=excluded.revision,draft=excluded.draft,state=excluded.state;
 IF command IN ('publish','restore') THEN
  INSERT INTO merchants.store_media_publications(store_id,revision,media,actor) VALUES(target,next_revision,chosen,actor);
  UPDATE merchants.store_media SET published_revision=next_revision WHERE store_id=target;
 END IF;
 RETURN merchants.read_store_media(subject,target,operator_mode);
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION merchants.public_store_media(targets bigint[]) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT coalesce(jsonb_agg(jsonb_build_object('storeId',m.store_id,
  'logo',CASE WHEN p.media->'logo'='null'::jsonb THEN NULL ELSE (p.media->'logo')-'rightsReference' END,
  'cover',CASE WHEN p.media->'cover'='null'::jsonb THEN NULL ELSE (p.media->'cover')-'rightsReference' END) ORDER BY m.store_id),'[]'::jsonb)
 FROM merchants.store_media m JOIN merchants.store_media_publications p
  ON p.store_id=m.store_id AND p.revision=m.published_revision
 JOIN merchants.direct_stores s ON s.id=m.store_id
 WHERE m.store_id=ANY(targets) AND cardinality(targets) BETWEEN 1 AND 50
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION merchants.public_store_media_image(target bigint,kind text,digest text) RETURNS bytea
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT a.image FROM merchants.store_media_assets a
 JOIN merchants.store_media m ON m.store_id=a.store_id
 JOIN merchants.store_media_publications p ON p.store_id=m.store_id AND p.revision=m.published_revision
 JOIN merchants.direct_stores s ON s.id=m.store_id
 WHERE a.store_id=$1 AND a.kind=$2 AND a.digest=$3 AND p.media->$2->>'digest'=$3
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.store_media_preview(bigint,jsonb),merchants.read_store_media(uuid,bigint,boolean),
 merchants.change_store_media(uuid,bigint,boolean,bigint,text,jsonb,bytea,bigint),
 merchants.public_store_media(bigint[]),merchants.public_store_media_image(bigint,text,text) FROM PUBLIC,scope_runtime;
GRANT EXECUTE ON FUNCTION merchants.read_store_media(uuid,bigint,boolean),
 merchants.change_store_media(uuid,bigint,boolean,bigint,text,jsonb,bytea,bigint),
 merchants.public_store_media(bigint[]),merchants.public_store_media_image(bigint,text,text) TO scope_runtime;
-- +goose Down
-- Retain reviewed Store media and publication history.
