-- +goose Up
CREATE TABLE merchants.store_media_attestations (
 store_id bigint NOT NULL REFERENCES merchants.store_owners(store_id),
 revision bigint NOT NULL CHECK(revision>0), kind text NOT NULL CHECK(kind IN ('logo','cover')),
 digest text NOT NULL, actor bigint NOT NULL REFERENCES identity.people(id),
 rights_reference text NOT NULL, attested_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(store_id,revision)
);
REVOKE ALL ON merchants.store_media_attestations FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.read_store_media(subject uuid,target bigint,operator_mode boolean) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb;
BEGIN
 IF operator_mode IS NULL THEN RETURN '400'::jsonb; END IF;
 IF merchants.appearance_access(subject,target,operator_mode) IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT jsonb_build_object('revision',coalesce(m.revision,0)::text,'state',coalesce(m.state,'draft'),
  'draft',merchants.store_media_preview(target,coalesce(m.draft,'{"logo":null,"cover":null}'::jsonb)),
  'publishedRevision',m.published_revision::text,'history',coalesce((
   SELECT jsonb_agg(p.revision::text ORDER BY p.revision DESC) FROM (
    SELECT revision FROM merchants.store_media_publications WHERE store_id=target ORDER BY revision DESC LIMIT 50
   ) p),'[]'::jsonb)) INTO result
 FROM (SELECT 1) seed LEFT JOIN merchants.store_media m ON m.store_id=target;
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.store_media_revision(subject uuid,target bigint,revision bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb;
BEGIN
 IF merchants.appearance_access(subject,target,true) IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT jsonb_build_object('revision',p.revision::text,'draft',merchants.store_media_preview(target,p.media))
 INTO result FROM merchants.store_media_publications p WHERE p.store_id=target AND p.revision=store_media_revision.revision;
 RETURN coalesce(result,'404'::jsonb);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.change_store_media(subject uuid,target bigint,operator_mode boolean,
 expected bigint,command text,value jsonb,image bytea,restore bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; m merchants.store_media%ROWTYPE; chosen jsonb; v_kind text; d text; v_alt text; rights text; next_revision bigint;
BEGIN
 IF operator_mode IS NULL THEN RETURN '400'::jsonb; END IF;
 IF (command IN ('upload','remove','submit') AND operator_mode IS DISTINCT FROM FALSE) OR
    (command IN ('publish','return','restore') AND operator_mode IS DISTINCT FROM TRUE) THEN RETURN '404'::jsonb; END IF;
 actor:=merchants.appearance_access(subject,target,operator_mode);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM merchants.store_owners WHERE store_id=target FOR UPDATE;
 SELECT * INTO m FROM merchants.store_media WHERE store_id=target;
 IF expected IS NULL OR expected<0 THEN RETURN '400'::jsonb; END IF;
 IF coalesce(m.revision,0)<>expected OR expected=9223372036854775807 THEN RETURN '409'::jsonb; END IF;
 next_revision:=expected+1;
 chosen:=coalesce(m.draft,'{"logo":null,"cover":null}'::jsonb);
 IF command IN ('submit','publish') AND EXISTS(
  SELECT FROM jsonb_each(chosen) e WHERE e.value<>'null'::jsonb AND NOT EXISTS(
   SELECT FROM merchants.store_media_attestations a WHERE a.store_id=target AND a.kind=e.key
    AND a.digest=e.value->>'digest' AND a.rights_reference=e.value->>'rightsReference')) THEN
  RETURN '409'::jsonb;
 END IF;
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
  INSERT INTO merchants.store_media_assets(store_id,kind,digest,image) VALUES(target,v_kind,d,image) ON CONFLICT DO NOTHING;
  INSERT INTO merchants.store_media_attestations(store_id,revision,kind,digest,actor,rights_reference)
   VALUES(target,next_revision,v_kind,d,actor,rights);
  chosen:=jsonb_set(chosen,ARRAY[v_kind],jsonb_build_object('digest',d,'alt',v_alt,'rightsReference',rights));
 ELSIF command='remove' THEN
  v_kind:=value->>'kind';
  IF value IS NULL OR jsonb_typeof(value)<>'object' OR (SELECT count(*) FROM jsonb_object_keys(value))<>1
   OR v_kind IS NULL OR v_kind NOT IN ('logo','cover') OR image IS NOT NULL OR restore IS NOT NULL THEN RETURN '400'::jsonb; END IF;
  chosen:=jsonb_set(chosen,ARRAY[v_kind],'null'::jsonb);
 ELSIF command IN ('submit','publish','return') THEN
  IF value IS NOT NULL OR image IS NOT NULL OR restore IS NOT NULL THEN RETURN '400'::jsonb; END IF;
  IF m.revision IS NULL OR (command='submit' AND m.state<>'draft') OR
   (command IN ('publish','return') AND (operator_mode IS DISTINCT FROM TRUE OR m.state<>'submitted')) THEN RETURN '409'::jsonb; END IF;
 ELSIF command='restore' THEN
  IF operator_mode IS DISTINCT FROM TRUE OR value IS NOT NULL OR image IS NOT NULL OR restore IS NULL THEN RETURN '400'::jsonb; END IF;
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
 -- Unsubmitted replacements may be discarded. Attested and published images
 -- retain their attestation. Published images remain available for recovery.
 DELETE FROM merchants.store_media_assets a WHERE a.store_id=target
  AND chosen->a.kind->>'digest' IS DISTINCT FROM a.digest
  AND NOT EXISTS(SELECT FROM merchants.store_media_publications p WHERE p.store_id=target
   AND p.media->a.kind->>'digest'=a.digest);
 RETURN merchants.read_store_media(subject,target,operator_mode);
END;
$$;
-- +goose StatementEnd

REVOKE ALL ON FUNCTION merchants.store_media_revision(uuid,bigint,bigint) FROM PUBLIC,scope_runtime;
GRANT EXECUTE ON FUNCTION merchants.store_media_revision(uuid,bigint,bigint) TO scope_runtime;

-- +goose Down
-- Retain media, attestations and publication history. Recover with a forward migration.
