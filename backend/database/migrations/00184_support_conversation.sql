-- +goose Up
SET LOCAL check_function_bodies = off;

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
CREATE FUNCTION support.note_json(n support.internal_notes) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('id',n.id,'body',n.body,'createdAt',n.created_at);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.note_json(n support.internal_notes) FROM PUBLIC;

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
