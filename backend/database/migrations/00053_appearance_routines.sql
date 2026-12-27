-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION appearance.app_state(subject uuid, app_name text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
 IF appearance.operator_person(subject) IS NULL THEN RETURN '403'::jsonb; END IF;
 SELECT jsonb_build_object('revision',a.revision::text,'draft',coalesce(a.draft,a.published,appearance.default_value(a.app)),
  'published',coalesce(a.published,appearance.default_value(a.app)),'publishedRevision',a.published_revision::text,
  'history',coalesce((SELECT jsonb_agg(p.revision::text ORDER BY p.revision DESC) FROM appearance.publications p WHERE p.app=a.app),'[]'::jsonb))
 INTO result FROM appearance.applications a WHERE a.app=app_name;
 RETURN coalesce(result,'404'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION appearance.app_state(subject uuid, app_name text) FROM PUBLIC;
GRANT ALL ON FUNCTION appearance.app_state(subject uuid, app_name text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION appearance.change_app(subject uuid, app_name text, expected bigint, command text, v jsonb, restore bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; a appearance.applications%ROWTYPE; chosen jsonb; n bigint;
BEGIN
 actor:=appearance.operator_person(subject);
 IF actor IS NULL THEN RETURN '403'::jsonb; END IF;
 SELECT * INTO a FROM appearance.applications WHERE app=app_name FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF expected IS NULL OR expected<0 THEN RETURN '400'::jsonb; END IF;
 IF a.revision<>expected OR expected=9223372036854775807 THEN RETURN '409'::jsonb; END IF;
 n:=expected+1;
 IF command='save' AND appearance.valid_value(app_name,v) AND restore IS NULL THEN chosen:=v;
 ELSIF command='publish' AND v IS NULL AND restore IS NULL AND a.draft IS NOT NULL THEN chosen:=a.draft;
 ELSIF command='restore' AND v IS NULL AND restore IS NOT NULL THEN
  SELECT value INTO chosen FROM appearance.publications WHERE app=app_name AND revision=restore;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 ELSE RETURN '400'::jsonb; END IF;
 UPDATE appearance.applications SET revision=n,draft=chosen WHERE app=app_name;
 IF command IN ('publish','restore') THEN
  INSERT INTO appearance.publications(app,revision,value,actor) VALUES(app_name,n,chosen,actor);
  UPDATE appearance.applications SET published=chosen,published_revision=n WHERE app=app_name;
 END IF;
 RETURN appearance.app_state(subject,app_name);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION appearance.change_app(subject uuid, app_name text, expected bigint, command text, v jsonb, restore bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION appearance.change_app(subject uuid, app_name text, expected bigint, command text, v jsonb, restore bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION appearance.change_personal(subject uuid, expected bigint, new_accent text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint; rev bigint;
BEGIN
 person:=appearance.merchant_person(subject);
 IF person IS NULL THEN RETURN '403'::jsonb; END IF;
 -- Serialize first writes and policy changes with existing application row locks.
 PERFORM 1 FROM appearance.applications WHERE app='merchant' FOR SHARE;
 IF NOT (appearance.public_value('merchant')->>'personalAllowed')::boolean THEN RETURN '403'::jsonb; END IF;
 PERFORM 1 FROM identity.people WHERE id=person FOR UPDATE;
 SELECT revision INTO rev FROM appearance.personal WHERE person_id=person;
 IF expected IS NULL OR expected<0 OR (new_accent IS NOT NULL AND NOT merchants.valid_appearance(jsonb_build_object('template','classic','accent',new_accent))) THEN RETURN '400'::jsonb; END IF;
 IF coalesce(rev,0)<>expected OR expected=9223372036854775807 THEN RETURN '409'::jsonb; END IF;
 INSERT INTO appearance.personal(person_id,revision,accent) VALUES(person,expected+1,new_accent)
 ON CONFLICT(person_id) DO UPDATE SET revision=excluded.revision,accent=excluded.accent;
 RETURN appearance.personal_state(subject);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION appearance.change_personal(subject uuid, expected bigint, new_accent text) FROM PUBLIC;
GRANT ALL ON FUNCTION appearance.change_personal(subject uuid, expected bigint, new_accent text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION appearance.default_value(app text) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT CASE WHEN app='stores' THEN '{"template":"classic","accent":"#176344"}'::jsonb
 ELSE jsonb_build_object('accent','#B94700','personalAllowed',app='merchant') END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION appearance.default_value(app text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION appearance.merchant_person(subject uuid) RETURNS bigint
    LANGUAGE sql
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT l.person_id FROM identity.identity_links l JOIN merchants.merchants m ON m.person_id=l.person_id
 WHERE l.provider_subject=subject AND m.state='active' FOR SHARE OF l,m;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION appearance.merchant_person(subject uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION appearance.operator_person(subject uuid) RETURNS bigint
    LANGUAGE sql
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT l.person_id FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
 WHERE l.provider_subject=subject AND o.state='active' FOR SHARE OF l,o;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION appearance.operator_person(subject uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION appearance.personal_state(subject uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint; p appearance.personal%ROWTYPE; v jsonb;
BEGIN
 person:=appearance.merchant_person(subject);
 IF person IS NULL THEN RETURN '403'::jsonb; END IF;
 SELECT * INTO p FROM appearance.personal WHERE person_id=person;
 v:=appearance.public_value('merchant');
 RETURN jsonb_build_object('revision',coalesce(p.revision,0)::text,'accent',p.accent,
  'allowed',v->'personalAllowed','effectiveAccent',CASE WHEN (v->>'personalAllowed')::boolean THEN coalesce(p.accent,v->>'accent') ELSE v->>'accent' END);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION appearance.personal_state(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION appearance.personal_state(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION appearance.public_value(app_name text) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT coalesce(a.published,appearance.default_value(a.app)) FROM appearance.applications a WHERE a.app=app_name;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION appearance.public_value(app_name text) FROM PUBLIC;
GRANT ALL ON FUNCTION appearance.public_value(app_name text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION appearance.valid_value(app text, v jsonb) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF app='stores' THEN RETURN merchants.valid_appearance(v); END IF;
 IF app IS NULL OR app NOT IN ('customer','merchant','captain','operator')
  OR v IS NULL OR jsonb_typeof(v) IS DISTINCT FROM 'object' THEN RETURN false; END IF;
 IF (SELECT count(*) FROM jsonb_object_keys(v)) NOT IN (2,3)
  OR EXISTS(SELECT FROM jsonb_object_keys(v) k WHERE k NOT IN ('accent','personalAllowed','font'))
  OR jsonb_typeof(v->'personalAllowed') IS DISTINCT FROM 'boolean'
  OR jsonb_typeof(v->'accent') IS DISTINCT FROM 'string'
  OR (app<>'merchant' AND v->'personalAllowed'<>'false'::jsonb)
  OR (v ? 'font' AND (jsonb_typeof(v->'font') IS DISTINCT FROM 'string' OR v->>'font' NOT IN ('readex','ibm-plex','cairo')))
 THEN RETURN false; END IF;
 RETURN merchants.valid_appearance(jsonb_build_object('template','classic','accent',v->>'accent'));
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION appearance.valid_value(app text, v jsonb) FROM PUBLIC;
