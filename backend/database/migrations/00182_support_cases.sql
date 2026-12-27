-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION support.actor(subject uuid, as_operator boolean) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION support.actor(subject uuid, as_operator boolean) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION support.case_json(c support.cases) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('id',c.id,'orderId',c.order_id,'subject',c.subject,'state',c.state,
 'createdAt',c.created_at,'resolution',c.resolution,
 'latestMessageId',(SELECT max(m.id) FROM support.messages m WHERE m.case_id=c.id));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.case_json(c support.cases) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION support.create_case(subject uuid, target_order bigint, key uuid, title text, message text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION support.create_case(subject uuid, target_order bigint, key uuid, title text, message text) FROM PUBLIC;
GRANT ALL ON FUNCTION support.create_case(subject uuid, target_order bigint, key uuid, title text, message text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.list_cases(subject uuid, as_operator boolean, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE v_actor bigint; result jsonb;
BEGIN
 v_actor:=support.actor(subject,as_operator);
 IF v_actor IS NULL THEN RETURN '404'::jsonb; END IF;
 WITH activity AS (
  SELECT m.case_id,max(m.id) AS latest FROM support.messages m
  JOIN support.cases c ON c.id=m.case_id
  WHERE as_operator OR c.customer_id=v_actor GROUP BY m.case_id
 ), page AS MATERIALIZED (
  SELECT c AS item,a.latest FROM activity a JOIN support.cases c ON c.id=a.case_id
  WHERE before_id IS NULL OR a.latest<before_id ORDER BY a.latest DESC LIMIT 51
 )
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(support.case_json(p.item) ORDER BY p.latest DESC)
 FROM (SELECT * FROM page ORDER BY latest DESC LIMIT 50) p),'[]'::jsonb),'more',(SELECT count(*)>50 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.list_cases(subject uuid, as_operator boolean, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION support.list_cases(subject uuid, as_operator boolean, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.operator_order_queue(subject uuid, before_id bigint, target_order bigint, filter_state text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE v_actor bigint; result jsonb;
BEGIN
 v_actor:=support.actor(subject,true);
 IF v_actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF target_order IS NULL OR target_order<1 OR filter_state IS NULL OR filter_state NOT IN ('all','open','resolved','escalated') THEN RETURN '400'::jsonb; END IF;
 WITH page AS MATERIALIZED (
  SELECT c AS item,m.id AS latest FROM support.cases c
  CROSS JOIN LATERAL (SELECT id FROM support.messages WHERE case_id=c.id ORDER BY id DESC LIMIT 1) m
  WHERE c.order_id=target_order AND (before_id IS NULL OR m.id<before_id) AND
   (filter_state='all' OR c.state=filter_state OR
    (filter_state='escalated' AND c.state='open' AND EXISTS(SELECT 1 FROM support.escalations e WHERE e.case_id=c.id)))
  ORDER BY m.id DESC LIMIT 51
 )
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(support.case_json(p.item) ORDER BY p.latest DESC)
 FROM (SELECT * FROM page ORDER BY latest DESC LIMIT 50) p),'[]'::jsonb),'more',(SELECT count(*)>50 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.operator_order_queue(subject uuid, before_id bigint, target_order bigint, filter_state text) FROM PUBLIC;
GRANT ALL ON FUNCTION support.operator_order_queue(subject uuid, before_id bigint, target_order bigint, filter_state text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.operator_queue(subject uuid, before_id bigint, filter_state text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE v_actor bigint; result jsonb;
BEGIN
 v_actor:=support.actor(subject,true);
 IF v_actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF filter_state IS NULL OR filter_state NOT IN ('all','open','resolved','escalated') THEN RETURN '400'::jsonb; END IF;
 WITH activity AS (
  SELECT m.case_id,max(m.id) AS latest FROM support.messages m JOIN support.cases c ON c.id=m.case_id
  WHERE filter_state='all' OR c.state=filter_state OR
   (filter_state='escalated' AND c.state='open' AND EXISTS(SELECT 1 FROM support.escalations e WHERE e.case_id=c.id))
  GROUP BY m.case_id
 ), page AS MATERIALIZED (
  SELECT c AS item,a.latest FROM activity a JOIN support.cases c ON c.id=a.case_id
  WHERE before_id IS NULL OR a.latest<before_id ORDER BY a.latest DESC LIMIT 51
 )
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(support.case_json(p.item) ORDER BY p.latest DESC)
 FROM (SELECT * FROM page ORDER BY latest DESC LIMIT 50) p),'[]'::jsonb),'more',(SELECT count(*)>50 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.operator_queue(subject uuid, before_id bigint, filter_state text) FROM PUBLIC;
GRANT ALL ON FUNCTION support.operator_queue(subject uuid, before_id bigint, filter_state text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.read_case(subject uuid, as_operator boolean, target bigint, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION support.read_case(subject uuid, as_operator boolean, target bigint, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION support.read_case(subject uuid, as_operator boolean, target bigint, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.resolve(subject uuid, target bigint, explanation text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE v_actor bigint; c support.cases%ROWTYPE;
BEGIN
 v_actor:=support.actor(subject,true);
 IF v_actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF explanation IS NULL OR char_length(explanation) NOT BETWEEN 1 AND 1000 OR
 explanation<>btrim(explanation) OR explanation ~ '[[:cntrl:]]' THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO c FROM support.cases WHERE id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF c.state='resolved' THEN
  IF c.resolution IS DISTINCT FROM explanation THEN RETURN '409'::jsonb; END IF;
 ELSE
  UPDATE support.cases SET state='resolved',resolved_by=v_actor,resolved_at=clock_timestamp(),resolution=explanation
  WHERE id=target RETURNING * INTO c;
 END IF;
 RETURN support.case_json(c);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.resolve(subject uuid, target bigint, explanation text) FROM PUBLIC;
GRANT ALL ON FUNCTION support.resolve(subject uuid, target bigint, explanation text) TO scope_runtime;
