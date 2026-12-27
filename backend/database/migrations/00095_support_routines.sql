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
CREATE FUNCTION support.add_note(subject uuid, target bigint, key uuid, message text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE v_actor bigint; c support.cases%ROWTYPE; n support.internal_notes%ROWTYPE;
BEGIN
 v_actor:=support.actor(subject,true);
 IF v_actor IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO c FROM support.cases WHERE id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF key IS NULL OR key='00000000-0000-0000-0000-000000000000' OR message IS NULL OR
 char_length(message) NOT BETWEEN 1 AND 1000 OR message<>btrim(message) OR message ~ '[[:cntrl:]]' THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO n FROM support.internal_notes WHERE case_id=target AND operator_id=v_actor AND request_id=key;
 IF FOUND THEN
  IF n.body<>message THEN RETURN '409'::jsonb; END IF;
 ELSE
  IF c.state<>'open' THEN RETURN '409'::jsonb; END IF;
  INSERT INTO support.internal_notes(case_id,operator_id,request_id,body) VALUES(target,v_actor,key,message) RETURNING * INTO n;
 END IF;
 RETURN support.note_json(n);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.add_note(subject uuid, target bigint, key uuid, message text) FROM PUBLIC;
GRANT ALL ON FUNCTION support.add_note(subject uuid, target bigint, key uuid, message text) TO scope_runtime;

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
CREATE FUNCTION support.contact_delivery_arrival(subject uuid, target bigint, key uuid, message text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint; customer bigint; a fulfillment.delivery_arrivals; c support.cases; prior text;
BEGIN
 person:=support.actor(subject,true);
 IF person IS NULL THEN RETURN '404'::jsonb; END IF;
 IF key IS NULL OR key='00000000-0000-0000-0000-000000000000'::uuid OR message IS NULL
  OR char_length(message) NOT BETWEEN 1 AND 1000 OR message<>btrim(message) OR message ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
 SELECT customer_person_id INTO customer FROM commerce.orders WHERE id=target AND status='ready' FOR UPDATE;
 IF NOT FOUND OR NOT EXISTS(SELECT FROM fulfillment.deliveries WHERE order_id=target AND stage='picked_up') THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO a FROM fulfillment.delivery_arrivals WHERE order_id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF a.contact_case_id IS NOT NULL THEN
  SELECT body INTO prior FROM support.messages WHERE case_id=a.contact_case_id AND actor_id=person AND role='operator' AND request_id=key;
  IF prior IS DISTINCT FROM message THEN RETURN '409'::jsonb; END IF;
  RETURN fulfillment.arrival_json(a,'operator');
 END IF;
 IF a.acknowledged_at IS NOT NULL OR a.resolved_at IS NOT NULL OR clock_timestamp()<a.arrived_at+interval '5 minutes'
 THEN RETURN '409'::jsonb; END IF;
 INSERT INTO support.cases(order_id,customer_id,request_id,subject)
 VALUES(target,customer,key,'متابعة وصول التوصيل') ON CONFLICT(customer_id,request_id) DO NOTHING RETURNING * INTO c;
 IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
 INSERT INTO support.messages(case_id,actor_id,role,request_id,body) VALUES(c.id,person,'operator',key,message);
 UPDATE fulfillment.delivery_arrivals SET contact_case_id=c.id WHERE order_id=target RETURNING * INTO a;
 RETURN fulfillment.arrival_json(a,'operator');
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.contact_delivery_arrival(subject uuid, target bigint, key uuid, message text) FROM PUBLIC;
GRANT ALL ON FUNCTION support.contact_delivery_arrival(subject uuid, target bigint, key uuid, message text) TO scope_runtime;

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
CREATE FUNCTION support.escalate(subject uuid, target bigint, key uuid, explanation text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE v_actor bigint; c support.cases%ROWTYPE; e support.escalations%ROWTYPE;
BEGIN
 v_actor:=support.actor(subject,true);
 IF v_actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF key IS NULL OR key='00000000-0000-0000-0000-000000000000' OR explanation IS NULL OR
 char_length(explanation) NOT BETWEEN 1 AND 1000 OR explanation<>btrim(explanation) OR explanation ~ '[[:cntrl:]]' THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO c FROM support.cases WHERE id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO e FROM support.escalations WHERE case_id=target;
 IF FOUND THEN
  IF e.actor_id<>v_actor OR e.request_id<>key OR e.reason<>explanation THEN RETURN '409'::jsonb; END IF;
 ELSE
  IF c.state<>'open' THEN RETURN '409'::jsonb; END IF;
  INSERT INTO support.escalations(case_id,actor_id,request_id,reason) VALUES(target,v_actor,key,explanation) RETURNING * INTO e;
 END IF;
 RETURN support.escalation_json(e);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.escalate(subject uuid, target bigint, key uuid, explanation text) FROM PUBLIC;
GRANT ALL ON FUNCTION support.escalate(subject uuid, target bigint, key uuid, explanation text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.escalation_json(e support.escalations) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('caseId',e.case_id,'actorId',e.actor_id,'reason',e.reason,'createdAt',e.created_at);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.escalation_json(e support.escalations) FROM PUBLIC;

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
CREATE FUNCTION support.note_json(n support.internal_notes) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('id',n.id,'body',n.body,'createdAt',n.created_at);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.note_json(n support.internal_notes) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION support.notification_history(subject uuid, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE v_actor bigint; result jsonb;
BEGIN
 v_actor:=support.actor(subject,false);
 IF v_actor IS NULL THEN RETURN '404'::jsonb; END IF;
 WITH page AS MATERIALIZED (
  SELECT * FROM support.notifications WHERE customer_id=v_actor
  AND (before_id IS NULL OR id<before_id) ORDER BY id DESC LIMIT 51
 )
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(jsonb_build_object(
 'id',id,'caseId',case_id,'kind',kind,'createdAt',created_at,'read',read_at IS NOT NULL) ORDER BY id DESC)
 FROM (SELECT * FROM page ORDER BY id DESC LIMIT 50) p),'[]'::jsonb),
 'more',(SELECT count(*)>50 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.notification_history(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION support.notification_history(subject uuid, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.notify_reply() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF NEW.role='operator' THEN
  INSERT INTO support.notifications(case_id,customer_id,kind,message_id)
  SELECT id,customer_id,'reply',NEW.id FROM support.cases WHERE id=NEW.case_id;
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.notify_reply() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION support.notify_resolution() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF OLD.state='open' AND NEW.state='resolved' THEN
  INSERT INTO support.notifications(case_id,customer_id,kind) VALUES(NEW.id,NEW.customer_id,'resolved');
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.notify_resolution() FROM PUBLIC;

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
CREATE FUNCTION support.read_escalation(subject uuid, target bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE v_actor bigint; e support.escalations%ROWTYPE;
BEGIN
 v_actor:=support.actor(subject,true);
 IF v_actor IS NULL OR NOT EXISTS(SELECT 1 FROM support.cases WHERE id=target) THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO e FROM support.escalations WHERE case_id=target;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 RETURN support.escalation_json(e);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.read_escalation(subject uuid, target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION support.read_escalation(subject uuid, target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.read_notes(subject uuid, target bigint, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE v_actor bigint; result jsonb;
BEGIN
 v_actor:=support.actor(subject,true);
 IF v_actor IS NULL OR NOT EXISTS(SELECT 1 FROM support.cases WHERE id=target) THEN RETURN '404'::jsonb; END IF;
 WITH page AS MATERIALIZED (SELECT * FROM support.internal_notes WHERE case_id=target
 AND (before_id IS NULL OR id<before_id) ORDER BY id DESC LIMIT 51)
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(support.note_json(p::support.internal_notes) ORDER BY id DESC)
 FROM (SELECT * FROM page ORDER BY id DESC LIMIT 50) p),'[]'::jsonb),'more',(SELECT count(*)>50 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.read_notes(subject uuid, target bigint, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION support.read_notes(subject uuid, target bigint, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.read_notification(subject uuid, target bigint) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE v_actor bigint;
BEGIN
 v_actor:=support.actor(subject,false);
 IF v_actor IS NULL THEN RETURN 404; END IF;
 UPDATE support.notifications SET read_at=coalesce(read_at,clock_timestamp()) WHERE id=target AND customer_id=v_actor;
 IF NOT FOUND THEN RETURN 404; END IF;
 RETURN 200;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.read_notification(subject uuid, target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION support.read_notification(subject uuid, target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.reply(subject uuid, as_operator boolean, target bigint, key uuid, message text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION support.reply(subject uuid, as_operator boolean, target bigint, key uuid, message text) FROM PUBLIC;
GRANT ALL ON FUNCTION support.reply(subject uuid, as_operator boolean, target bigint, key uuid, message text) TO scope_runtime;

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

-- +goose StatementBegin
CREATE FUNCTION support.unread_notifications(subject uuid, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE v_actor bigint; result jsonb;
BEGIN
 v_actor:=support.actor(subject,false);
 IF v_actor IS NULL THEN RETURN '404'::jsonb; END IF;
 WITH page AS MATERIALIZED (SELECT * FROM support.notifications WHERE customer_id=v_actor AND read_at IS NULL
 AND (before_id IS NULL OR id<before_id) ORDER BY id DESC LIMIT 51)
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(jsonb_build_object('id',id,'caseId',case_id,
 'kind',kind,'createdAt',created_at) ORDER BY id DESC) FROM (SELECT * FROM page ORDER BY id DESC LIMIT 50) p),'[]'::jsonb),
 'more',(SELECT count(*)>50 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.unread_notifications(subject uuid, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION support.unread_notifications(subject uuid, before_id bigint) TO scope_runtime;
