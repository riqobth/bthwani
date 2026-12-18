-- +goose Up
CREATE SCHEMA appearance;
GRANT USAGE ON SCHEMA appearance TO scope_runtime;
CREATE TABLE appearance.applications (
 app text PRIMARY KEY CHECK (app IN ('customer','merchant','captain','operator','stores')),
 revision bigint NOT NULL DEFAULT 0 CHECK (revision>=0),
 draft jsonb,
 published jsonb,
 published_revision bigint
);
INSERT INTO appearance.applications(app) VALUES ('customer'),('merchant'),('captain'),('operator'),('stores');
CREATE TABLE appearance.publications (
 app text NOT NULL REFERENCES appearance.applications(app),
 revision bigint NOT NULL CHECK (revision>0),
 value jsonb NOT NULL,
 actor bigint NOT NULL REFERENCES identity.people(id),
 published_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(app,revision)
);
ALTER TABLE appearance.applications ADD FOREIGN KEY(app,published_revision)
 REFERENCES appearance.publications(app,revision);
CREATE TABLE appearance.personal (
 person_id bigint PRIMARY KEY REFERENCES identity.people(id),
 revision bigint NOT NULL CHECK (revision>0),
 accent text
);
REVOKE ALL ON ALL TABLES IN SCHEMA appearance FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION appearance.default_value(app text) RETURNS jsonb
LANGUAGE sql IMMUTABLE SET search_path=pg_catalog AS $$
 SELECT CASE WHEN app='stores' THEN '{"template":"classic","accent":"#176344"}'::jsonb
 ELSE jsonb_build_object('accent','#B94700','personalAllowed',app='merchant') END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION appearance.valid_value(app text,v jsonb) RETURNS boolean
LANGUAGE plpgsql IMMUTABLE SET search_path=pg_catalog AS $$
BEGIN
 IF app='stores' THEN RETURN merchants.valid_appearance(v); END IF;
 IF app NOT IN ('customer','merchant','captain','operator','stores') OR app IS NULL OR v IS NULL
  OR jsonb_typeof(v) IS DISTINCT FROM 'object'
  OR (SELECT count(*) FROM jsonb_object_keys(v))<>2
  OR jsonb_typeof(v->'personalAllowed') IS DISTINCT FROM 'boolean'
  OR jsonb_typeof(v->'accent') IS DISTINCT FROM 'string'
  OR (app<>'merchant' AND v->'personalAllowed'<>'false'::jsonb) THEN RETURN false; END IF;
 RETURN merchants.valid_appearance(jsonb_build_object('template','classic','accent',v->>'accent'));
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION appearance.public_value(app_name text) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT coalesce(a.published,appearance.default_value(a.app)) FROM appearance.applications a WHERE a.app=app_name;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION appearance.operator_person(subject uuid) RETURNS bigint
LANGUAGE sql VOLATILE SET search_path=pg_catalog AS $$
 SELECT l.person_id FROM identity.identity_links l JOIN operators.operators o ON o.person_id=l.person_id
 WHERE l.provider_subject=subject AND o.state='active' FOR SHARE OF l,o;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION appearance.merchant_person(subject uuid) RETURNS bigint
LANGUAGE sql VOLATILE SET search_path=pg_catalog AS $$
 SELECT l.person_id FROM identity.identity_links l JOIN merchants.merchants m ON m.person_id=l.person_id
 WHERE l.provider_subject=subject AND m.state='active' FOR SHARE OF l,m;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION appearance.app_state(subject uuid,app_name text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
-- +goose StatementBegin
CREATE FUNCTION appearance.change_app(subject uuid,app_name text,expected bigint,command text,v jsonb,restore bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
-- +goose StatementBegin
CREATE FUNCTION appearance.personal_state(subject uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
-- +goose StatementBegin
CREATE FUNCTION appearance.change_personal(subject uuid,expected bigint,new_accent text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
ALTER TABLE merchants.store_appearance_publications ADD COLUMN global_revision bigint NOT NULL DEFAULT 0 CHECK (global_revision>=0);
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.read_appearance(subject uuid,target bigint,operator_mode boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.change_appearance(subject uuid,target bigint,operator_mode boolean,
 expected bigint,command text,value jsonb,restore bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION merchants.public_appearance(target bigint) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT coalesce((SELECT p.appearance FROM merchants.store_appearance a
  JOIN merchants.store_appearance_publications p ON p.store_id=a.store_id AND p.revision=a.published_revision
  WHERE a.store_id=target AND p.global_revision=(SELECT coalesce(published_revision,0) FROM appearance.applications WHERE app='stores')),appearance.public_value('stores'))
 WHERE EXISTS(SELECT FROM merchants.direct_stores WHERE id=target);
$$;
-- +goose StatementEnd
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA appearance FROM PUBLIC,scope_runtime;
GRANT EXECUTE ON FUNCTION appearance.public_value(text),appearance.app_state(uuid,text),
 appearance.change_app(uuid,text,bigint,text,jsonb,bigint),appearance.personal_state(uuid),
 appearance.change_personal(uuid,bigint,text) TO scope_runtime;
-- +goose Down
-- Preserve published and personal appearance history through forward recovery.
