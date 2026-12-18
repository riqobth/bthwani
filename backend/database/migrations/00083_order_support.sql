-- +goose Up
CREATE SCHEMA support;
REVOKE ALL ON SCHEMA support FROM PUBLIC;
GRANT USAGE ON SCHEMA support TO scope_runtime;
CREATE TABLE support.cases (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 order_id bigint NOT NULL REFERENCES commerce.orders(id),
 customer_id bigint NOT NULL REFERENCES identity.people(id),
 request_id uuid NOT NULL,
 subject text NOT NULL CHECK (char_length(subject) BETWEEN 1 AND 120 AND subject=btrim(subject) AND subject !~ '[[:cntrl:]]'),
 state text NOT NULL DEFAULT 'open' CHECK (state IN ('open','resolved')),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 resolved_by bigint REFERENCES identity.people(id),
 resolved_at timestamptz,
 UNIQUE(customer_id,request_id),
 CHECK ((state='open' AND resolved_by IS NULL AND resolved_at IS NULL) OR
        (state='resolved' AND resolved_by IS NOT NULL AND resolved_at IS NOT NULL))
);
CREATE TABLE support.messages (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 case_id bigint NOT NULL REFERENCES support.cases(id),
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 role text NOT NULL CHECK (role IN ('customer','operator')),
 request_id uuid NOT NULL,
 body text NOT NULL CHECK (char_length(body) BETWEEN 1 AND 1000 AND body=btrim(body) AND body !~ '[[:cntrl:]]'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(case_id,actor_id,role,request_id)
);
CREATE INDEX support_cases_customer_idx ON support.cases(customer_id,id DESC);
CREATE INDEX support_messages_case_idx ON support.messages(case_id,id);
REVOKE ALL ON ALL TABLES IN SCHEMA support FROM PUBLIC,scope_runtime;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA support FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION support.actor(subject uuid, as_operator boolean) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE v_actor bigint;
BEGIN
 IF as_operator THEN
  SELECT l.person_id INTO v_actor FROM identity.identity_links l JOIN operators.operators o
   ON o.person_id=l.person_id AND o.state='active' WHERE l.provider_subject=subject FOR SHARE OF l,o;
 ELSE
  SELECT person_id INTO v_actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 END IF;
 RETURN v_actor;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION support.case_json(c support.cases) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('id',c.id,'orderId',c.order_id,'subject',c.subject,'state',c.state,'createdAt',c.created_at);
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION support.create_case(subject uuid, target_order bigint, key uuid, title text, message text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE v_actor bigint; c support.cases%ROWTYPE; first_body text;
BEGIN
 v_actor:=support.actor(subject,false);
 IF v_actor IS NULL OR NOT EXISTS(SELECT 1 FROM commerce.orders WHERE id=target_order AND customer_person_id=v_actor) THEN RETURN '404'::jsonb; END IF;
 IF key IS NULL OR key='00000000-0000-0000-0000-000000000000' OR title IS NULL OR message IS NULL OR
  char_length(title) NOT BETWEEN 1 AND 120 OR title<>btrim(title) OR title ~ '[[:cntrl:]]' OR
  char_length(message) NOT BETWEEN 1 AND 1000 OR message<>btrim(message) OR message ~ '[[:cntrl:]]' THEN RETURN '400'::jsonb; END IF;
 INSERT INTO support.cases(order_id,customer_id,request_id,subject) VALUES(target_order,v_actor,key,title)
 ON CONFLICT(customer_id,request_id) DO NOTHING RETURNING * INTO c;
 IF FOUND THEN
  INSERT INTO support.messages(case_id,actor_id,role,request_id,body) VALUES(c.id,v_actor,'customer',key,message);
 ELSE
  SELECT * INTO c FROM support.cases WHERE customer_id=v_actor AND request_id=key;
  SELECT body INTO first_body FROM support.messages WHERE case_id=c.id AND actor_id=v_actor AND role='customer' AND request_id=key;
  IF c.order_id<>target_order OR c.subject<>title OR first_body IS DISTINCT FROM message THEN RETURN '409'::jsonb; END IF;
 END IF;
 RETURN support.case_json(c);
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION support.list_cases(subject uuid, as_operator boolean, before_id bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE v_actor bigint; result jsonb;
BEGIN
 v_actor:=support.actor(subject,as_operator);
 IF v_actor IS NULL THEN RETURN '404'::jsonb; END IF;
 WITH page AS MATERIALIZED (
 SELECT * FROM support.cases WHERE (as_operator OR customer_id=v_actor) AND (before_id IS NULL OR id<before_id)
 ORDER BY id DESC LIMIT 51)
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(support.case_json(p::support.cases) ORDER BY id DESC)
 FROM (SELECT * FROM page ORDER BY id DESC LIMIT 50) p),'[]'::jsonb),'more',(SELECT count(*)>50 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION support.read_case(subject uuid, as_operator boolean, target bigint, before_id bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE v_actor bigint; c support.cases%ROWTYPE; result jsonb;
BEGIN
 v_actor:=support.actor(subject,as_operator);
 SELECT * INTO c FROM support.cases WHERE id=target AND (as_operator OR customer_id=v_actor) AND v_actor IS NOT NULL FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 WITH page AS MATERIALIZED (SELECT * FROM support.messages WHERE case_id=target AND (before_id IS NULL OR id<before_id) ORDER BY id DESC LIMIT 51)
 SELECT jsonb_build_object('case',support.case_json(c),'items',coalesce((SELECT jsonb_agg(jsonb_build_object(
 'id',p.id,'role',p.role,'body',p.body,'createdAt',p.created_at) ORDER BY p.id DESC)
 FROM (SELECT * FROM page ORDER BY id DESC LIMIT 50) p),'[]'::jsonb),'more',(SELECT count(*)>50 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION support.reply(subject uuid, as_operator boolean, target bigint, key uuid, message text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE v_actor bigint; c support.cases%ROWTYPE; m support.messages%ROWTYPE; role_name text;
BEGIN
 v_actor:=support.actor(subject,as_operator);
 SELECT * INTO c FROM support.cases WHERE id=target AND (as_operator OR customer_id=v_actor) AND v_actor IS NOT NULL FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF key IS NULL OR key='00000000-0000-0000-0000-000000000000' OR message IS NULL OR
 char_length(message) NOT BETWEEN 1 AND 1000 OR message<>btrim(message) OR message ~ '[[:cntrl:]]' THEN RETURN '400'::jsonb; END IF;
 role_name:=CASE WHEN as_operator THEN 'operator' ELSE 'customer' END;
 SELECT * INTO m FROM support.messages WHERE case_id=target AND actor_id=v_actor AND role=role_name AND request_id=key;
 IF FOUND THEN
  IF m.body<>message THEN RETURN '409'::jsonb; END IF;
 ELSE
  IF c.state<>'open' THEN RETURN '409'::jsonb; END IF;
  INSERT INTO support.messages(case_id,actor_id,role,request_id,body) VALUES(target,v_actor,role_name,key,message) RETURNING * INTO m;
 END IF;
 RETURN jsonb_build_object('id',m.id,'role',m.role,'body',m.body,'createdAt',m.created_at);
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION support.resolve(subject uuid, target bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE v_actor bigint; c support.cases%ROWTYPE;
BEGIN
 v_actor:=support.actor(subject,true);
 IF v_actor IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO c FROM support.cases WHERE id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF c.state='open' THEN
  UPDATE support.cases SET state='resolved',resolved_by=v_actor,resolved_at=clock_timestamp() WHERE id=target RETURNING * INTO c;
 END IF;
 RETURN support.case_json(c);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA support FROM PUBLIC,scope_runtime;
GRANT EXECUTE ON FUNCTION support.create_case(uuid,bigint,uuid,text,text),support.list_cases(uuid,boolean,bigint),
 support.read_case(uuid,boolean,bigint,bigint),support.reply(uuid,boolean,bigint,uuid,text),support.resolve(uuid,bigint) TO scope_runtime;
