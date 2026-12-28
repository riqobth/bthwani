-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION merchants.appearance_access(subject uuid, target bigint, operator_mode boolean) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint;
BEGIN
 IF operator_mode THEN
  SELECT l.person_id INTO person FROM identity.identity_links l JOIN operators.operators o
   ON o.person_id=l.person_id AND o.state='active'
   JOIN merchants.store_owners s ON s.store_id=target
   WHERE l.provider_subject=subject FOR SHARE OF l,o;
 ELSE
  SELECT m.person_id INTO person FROM merchants.store_owners s
   JOIN merchants.merchants m ON m.id=s.merchant_id AND m.state='active'
   JOIN identity.identity_links l ON l.person_id=m.person_id
   JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=s.store_id AND g.revoked_at IS NULL
   WHERE s.store_id=target AND l.provider_subject=subject FOR SHARE OF m,l,g;
 END IF;
 RETURN person;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.appearance_access(subject uuid, target bigint, operator_mode boolean) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION merchants.change_appearance(subject uuid, target bigint, operator_mode boolean, expected bigint, command text, value jsonb, restore bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; a merchants.store_appearance%ROWTYPE; chosen jsonb; next_revision bigint; global_revision bigint;
BEGIN
 actor:=merchants.appearance_access(subject,target,operator_mode);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT coalesce(published_revision,0) INTO global_revision FROM appearance.applications WHERE app='stores' FOR SHARE;
 PERFORM 1 FROM merchants.store_owners WHERE store_id=target FOR UPDATE;
 SELECT * INTO a FROM merchants.store_appearance WHERE store_id=target;
 IF coalesce(a.revision,0)<>expected OR expected=9223372036854775807 THEN RETURN '409'::jsonb; END IF;
 IF expected IS NULL OR expected<0 THEN RETURN '400'::jsonb; END IF;
 next_revision:=expected+1;
 IF command='save' THEN
  IF NOT merchants.valid_appearance(value) OR value IS NULL OR restore IS NOT NULL THEN RETURN '400'::jsonb; END IF;
  chosen:=value;
 ELSIF command='submit' THEN
  IF a.revision IS NULL OR a.state<>'draft' OR value IS NOT NULL OR restore IS NOT NULL THEN RETURN '409'::jsonb; END IF;
  chosen:=a.draft;
 ELSIF command='publish' THEN
  IF NOT operator_mode OR a.revision IS NULL OR a.state<>'submitted' OR value IS NOT NULL OR restore IS NOT NULL THEN RETURN '409'::jsonb; END IF;
  chosen:=a.draft;
 ELSIF command='return' THEN
  IF NOT operator_mode OR a.revision IS NULL OR a.state<>'submitted' OR value IS NOT NULL OR restore IS NOT NULL THEN RETURN '409'::jsonb; END IF;
  chosen:=a.draft;
 ELSIF command='restore' THEN
  IF NOT operator_mode OR value IS NOT NULL OR restore IS NULL THEN RETURN '400'::jsonb; END IF;
  SELECT appearance INTO chosen FROM merchants.store_appearance_publications WHERE store_id=target AND revision=restore;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 ELSE RETURN '400'::jsonb;
 END IF;
 INSERT INTO merchants.store_appearance(store_id,revision,draft,state) VALUES(target,next_revision,chosen,
  CASE command WHEN 'submit' THEN 'submitted' WHEN 'publish' THEN 'published' WHEN 'restore' THEN 'published' ELSE 'draft' END)
 ON CONFLICT(store_id) DO UPDATE SET revision=excluded.revision,draft=excluded.draft,state=excluded.state;
 IF command IN ('publish','restore') THEN
  INSERT INTO merchants.store_appearance_publications(store_id,revision,appearance,actor,global_revision) VALUES(target,next_revision,chosen,actor,global_revision);
  UPDATE merchants.store_appearance SET published_revision=next_revision WHERE store_id=target;
 END IF;
 RETURN merchants.read_appearance(subject,target,operator_mode);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.change_appearance(subject uuid, target bigint, operator_mode boolean, expected bigint, command text, value jsonb, restore bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.change_appearance(subject uuid, target bigint, operator_mode boolean, expected bigint, command text, value jsonb, restore bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.public_appearance(target bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce((SELECT p.appearance FROM merchants.store_appearance a
  JOIN merchants.store_appearance_publications p ON p.store_id=a.store_id AND p.revision=a.published_revision
  WHERE a.store_id=target AND p.global_revision=(SELECT coalesce(published_revision,0) FROM appearance.applications WHERE app='stores')),appearance.public_value('stores'))
 WHERE EXISTS(SELECT FROM merchants.published_stores WHERE id=target);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.public_appearance(target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.public_appearance(target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.read_appearance(subject uuid, target bigint, operator_mode boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
 IF merchants.appearance_access(subject,target,operator_mode) IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT jsonb_build_object('revision',coalesce(a.revision,0)::text,'state',coalesce(a.state,'draft'),
  'draft',coalesce(a.draft,appearance.public_value('stores')),
  'publishedRevision',CASE WHEN EXISTS(SELECT FROM merchants.store_appearance_publications p WHERE p.store_id=target AND p.revision=a.published_revision AND p.global_revision=(SELECT coalesce(published_revision,0) FROM appearance.applications WHERE app='stores')) THEN a.published_revision::text ELSE NULL END,'history',coalesce((
   SELECT jsonb_agg(p.revision::text ORDER BY p.revision DESC) FROM merchants.store_appearance_publications p
   WHERE p.store_id=target),'[]'::jsonb)) INTO result
 FROM (SELECT 1) seed LEFT JOIN merchants.store_appearance a ON a.store_id=target;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.read_appearance(subject uuid, target bigint, operator_mode boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.read_appearance(subject uuid, target bigint, operator_mode boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.valid_appearance(value jsonb) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $_$
BEGIN
 IF value IS NULL OR jsonb_typeof(value) IS DISTINCT FROM 'object' THEN RETURN false; END IF;
 IF (value - 'sections' - 'template' - 'accent') <> '{}'::jsonb
    OR jsonb_typeof(value->'template') IS DISTINCT FROM 'string'
    OR jsonb_typeof(value->'accent') IS DISTINCT FROM 'string'
    OR value->>'template' NOT IN ('classic','featured')
    OR value->>'accent' !~ '^#[0-9A-F]{6}$' THEN RETURN false; END IF;
 IF value ? 'sections' AND value->'sections' NOT IN
    ('["campaigns","bundles"]'::jsonb,'["bundles","campaigns"]'::jsonb) THEN RETURN false; END IF;
 RETURN true;
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.valid_appearance(value jsonb) FROM PUBLIC;
