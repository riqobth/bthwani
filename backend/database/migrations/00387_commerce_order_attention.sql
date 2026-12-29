-- +goose Up
-- Commerce owns the policy and order deadlines. An unconfigured policy has no
-- timed actions. Ready pickup still produces an immediate service event.
CREATE TABLE commerce.order_attention_policies (
 version bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY CHECK(version BETWEEN 1 AND 9007199254740991),
 request_id uuid NOT NULL UNIQUE CHECK(request_id<>'00000000-0000-0000-0000-000000000000'::uuid),
 previous_version bigint NOT NULL CHECK(previous_version>=0),
 published_by bigint NOT NULL REFERENCES identity.people(id),
 published_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 reminder_seconds integer NOT NULL CHECK(reminder_seconds BETWEEN 60 AND 2592000),
 accept_escalation_seconds integer NOT NULL CHECK(accept_escalation_seconds BETWEEN 60 AND 2592000),
 pickup_escalation_seconds integer NOT NULL CHECK(pickup_escalation_seconds BETWEEN 60 AND 2592000),
 CHECK(reminder_seconds<accept_escalation_seconds)
);
CREATE TABLE commerce.order_attention_policy_head (
 singleton boolean PRIMARY KEY DEFAULT true CHECK(singleton),
 version bigint REFERENCES commerce.order_attention_policies(version)
);
INSERT INTO commerce.order_attention_policy_head(singleton) VALUES(true);

-- +goose StatementBegin
CREATE FUNCTION commerce.keep_order_attention_policy() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 RAISE EXCEPTION 'published order attention policies are immutable' USING ERRCODE='55000';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.keep_order_attention_policy() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.order_attention_policy_json(p commerce.order_attention_policies) RETURNS jsonb
 LANGUAGE sql STABLE STRICT SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('version',p.version,'reminderSeconds',p.reminder_seconds,
  'acceptEscalationSeconds',p.accept_escalation_seconds,'pickupEscalationSeconds',p.pickup_escalation_seconds,
  'publishedAt',p.published_at);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.order_attention_policy_json(p commerce.order_attention_policies) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.operator_order_attention_actor(subject uuid) RETURNS bigint
 LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT op.person_id FROM identity.identity_links l JOIN operators.operators op
  ON op.person_id=l.person_id AND op.state='active'
 WHERE l.provider_subject=subject FOR SHARE OF l,op;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.operator_order_attention_actor(subject uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.operator_order_attention_policy(subject uuid) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE p commerce.order_attention_policies%ROWTYPE;
BEGIN
 IF commerce.operator_order_attention_actor(subject) IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT v.* INTO p FROM commerce.order_attention_policy_head h
  JOIN commerce.order_attention_policies v ON v.version=h.version WHERE h.singleton;
 IF NOT FOUND THEN RETURN 'null'::jsonb; END IF;
 RETURN commerce.order_attention_policy_json(p);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.operator_order_attention_policy(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.operator_order_attention_policy(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.publish_order_attention_policy(subject uuid,request_key uuid,expected_version bigint,reminder_seconds integer,accept_escalation_seconds integer,pickup_escalation_seconds integer) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; current_version bigint; p commerce.order_attention_policies%ROWTYPE;
BEGIN
 actor:=commerce.operator_order_attention_actor(subject);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
  OR expected_version IS NULL OR expected_version NOT BETWEEN 0 AND 9007199254740991
  OR reminder_seconds IS NULL OR reminder_seconds NOT BETWEEN 60 AND 2592000
  OR accept_escalation_seconds IS NULL OR accept_escalation_seconds NOT BETWEEN 60 AND 2592000
  OR pickup_escalation_seconds IS NULL OR pickup_escalation_seconds NOT BETWEEN 60 AND 2592000
  OR reminder_seconds>=accept_escalation_seconds THEN RETURN '400'::jsonb; END IF;
 SELECT coalesce(h.version,0) INTO current_version FROM commerce.order_attention_policy_head h
  WHERE h.singleton FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'order attention policy head missing'; END IF;
 SELECT * INTO p FROM commerce.order_attention_policies WHERE request_id=request_key;
 IF FOUND THEN
  IF (p.previous_version,p.published_by,p.reminder_seconds,p.accept_escalation_seconds,p.pickup_escalation_seconds)
   IS DISTINCT FROM (expected_version,actor,reminder_seconds,accept_escalation_seconds,pickup_escalation_seconds)
  THEN RETURN '409'::jsonb; END IF;
  RETURN commerce.order_attention_policy_json(p);
 END IF;
 IF current_version<>expected_version THEN RETURN '409'::jsonb; END IF;
 INSERT INTO commerce.order_attention_policies(request_id,previous_version,published_by,reminder_seconds,
  accept_escalation_seconds,pickup_escalation_seconds)
 VALUES(request_key,expected_version,actor,reminder_seconds,accept_escalation_seconds,pickup_escalation_seconds)
 RETURNING * INTO p;
 UPDATE commerce.order_attention_policy_head SET version=p.version WHERE singleton;
 RETURN commerce.order_attention_policy_json(p);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.publish_order_attention_policy(subject uuid,request_key uuid,expected_version bigint,reminder_seconds integer,accept_escalation_seconds integer,pickup_escalation_seconds integer) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.publish_order_attention_policy(subject uuid,request_key uuid,expected_version bigint,reminder_seconds integer,accept_escalation_seconds integer,pickup_escalation_seconds integer) TO scope_runtime;

CREATE TABLE commerce.order_attention (
 order_id bigint PRIMARY KEY REFERENCES commerce.orders(id),
 policy_version bigint REFERENCES commerce.order_attention_policies(version),
 eligible_at timestamptz,
 eligibility_generation bigint NOT NULL DEFAULT 0 CHECK(eligibility_generation>=0),
 pickup_ready_at timestamptz
);
CREATE TABLE commerce.order_attention_events (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY CHECK(id BETWEEN 1 AND 9007199254740991),
 order_id bigint NOT NULL REFERENCES commerce.order_attention(order_id),
 policy_version bigint REFERENCES commerce.order_attention_policies(version),
 generation bigint NOT NULL DEFAULT 0 CHECK(generation>=0),
 kind text NOT NULL CHECK(kind IN ('store_reminder','accept_escalation','pickup_ready','pickup_escalation')),
 due_at timestamptz NOT NULL,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 state text NOT NULL DEFAULT 'pending' CHECK(state IN ('pending','done','suppressed')),
 UNIQUE(order_id,kind,generation),
 CHECK((kind IN ('pickup_ready','pickup_escalation') AND generation=0) OR
       (kind IN ('store_reminder','accept_escalation') AND generation>0)),
 CHECK(kind='pickup_ready' OR policy_version IS NOT NULL)
);
CREATE INDEX order_attention_events_pending ON commerce.order_attention_events(order_id,id) WHERE state='pending';
CREATE INDEX orders_attention_active ON commerce.orders(id) WHERE status IN ('pending','ready');

-- +goose StatementBegin
CREATE FUNCTION commerce.capture_order_attention() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE policy bigint; moment timestamptz; captured timestamptz;
BEGIN
 IF TG_OP='INSERT' THEN
  SELECT h.version INTO policy FROM commerce.order_attention_policy_head h WHERE h.singleton FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'order attention policy head missing'; END IF;
  INSERT INTO commerce.order_attention(order_id,policy_version) VALUES(NEW.id,policy);
 ELSIF OLD.status='accepted' AND NEW.status='ready' AND NEW.handover_method='pickup' THEN
  moment:=clock_timestamp();
  UPDATE commerce.order_attention SET pickup_ready_at=coalesce(pickup_ready_at,moment)
   WHERE order_id=NEW.id RETURNING policy_version,pickup_ready_at INTO policy,captured;
  -- Historical orders without a captured policy receive a ready notification,
  -- but have no inferred escalation deadline.
  IF NOT FOUND THEN
   INSERT INTO commerce.order_attention(order_id,pickup_ready_at) VALUES(NEW.id,moment);
   policy:=NULL;
  ELSE
   moment:=captured;
  END IF;
  INSERT INTO commerce.order_attention_events(order_id,policy_version,kind,due_at)
   VALUES(NEW.id,policy,'pickup_ready',moment) ON CONFLICT(order_id,kind,generation) DO NOTHING;
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.capture_order_attention() FROM PUBLIC;

-- Read-time visibility is deliberately current. Write paths additionally hold
-- the order lock via lock_order_attention_event.
-- +goose StatementBegin
CREATE FUNCTION commerce.order_attention_visible(event_id bigint) RETURNS boolean
 LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT EXISTS(
  SELECT FROM commerce.order_attention_events e JOIN commerce.orders o ON o.id=e.order_id
   JOIN commerce.order_attention a ON a.order_id=o.id
  WHERE e.id=event_id AND e.state<>'suppressed' AND e.due_at<=clock_timestamp()
   AND e.policy_version IS NOT DISTINCT FROM a.policy_version
   AND ((e.kind IN ('store_reminder','accept_escalation') AND o.status='pending' AND a.eligible_at IS NOT NULL AND e.generation=a.eligibility_generation
     AND finance.order_acceptance_ready(o.id) AND NOT inventory.has_expired_order_lots(o.id))
    OR (e.kind IN ('pickup_ready','pickup_escalation') AND o.status='ready'
     AND o.handover_method='pickup' AND a.pickup_ready_at IS NOT NULL))
 );
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.order_attention_visible(event_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.order_attention_visible(event_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.lock_order_attention_event(event_id bigint) RETURNS boolean
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE target bigint; e commerce.order_attention_events%ROWTYPE;
BEGIN
 SELECT order_id INTO target FROM commerce.order_attention_events WHERE id=event_id;
 IF NOT FOUND THEN RETURN false; END IF;
 -- All writers lock the order before the attention/event rows.
 PERFORM 1 FROM commerce.orders WHERE id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN false; END IF;
 SELECT * INTO e FROM commerce.order_attention_events WHERE id=event_id FOR UPDATE;
 IF NOT FOUND OR e.state='suppressed' THEN RETURN false; END IF;
 IF NOT commerce.order_attention_visible(event_id) THEN
  IF e.state='pending' THEN UPDATE commerce.order_attention_events SET state='suppressed' WHERE id=event_id; END IF;
  RETURN false;
 END IF;
 RETURN true;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.lock_order_attention_event(event_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.lock_order_attention_event(event_id bigint) TO scope_runtime;

-- Ascending cursor is wrapped by the worker at end of scan. Ineligible
-- pending orders cannot starve later orders. Pending events on closed orders
-- are also scanned so they can be suppressed.
-- +goose StatementBegin
CREATE FUNCTION commerce.next_order_attention_orders(after_id bigint) RETURNS SETOF bigint
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT id FROM (
  SELECT o.id FROM commerce.orders o JOIN commerce.order_attention a ON a.order_id=o.id
   WHERE o.id>coalesce(after_id,0) AND ((o.status='pending' AND a.policy_version IS NOT NULL)
    OR (o.status='ready' AND o.handover_method='pickup' AND a.pickup_ready_at IS NOT NULL))
  UNION
  SELECT e.order_id FROM commerce.order_attention_events e WHERE e.state='pending' AND e.order_id>coalesce(after_id,0)
 ) candidates ORDER BY id LIMIT 50;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.next_order_attention_orders(after_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.next_order_attention_orders(after_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.evaluate_order_attention(target bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE o commerce.orders%ROWTYPE; a commerce.order_attention%ROWTYPE;
 p commerce.order_attention_policies%ROWTYPE; moment timestamptz; e record; result jsonb;
BEGIN
 SELECT * INTO o FROM commerce.orders WHERE id=target FOR UPDATE SKIP LOCKED;
 IF NOT FOUND THEN RETURN '[]'::jsonb; END IF;
 SELECT * INTO a FROM commerce.order_attention WHERE order_id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN '[]'::jsonb; END IF;
 moment:=clock_timestamp();
 IF a.policy_version IS NOT NULL THEN
  SELECT * INTO STRICT p FROM commerce.order_attention_policies WHERE version=a.policy_version;
 END IF;
 IF o.status='pending' AND a.policy_version IS NOT NULL THEN
  IF finance.order_acceptance_ready(target) AND NOT inventory.has_expired_order_lots(target) THEN
   IF a.eligible_at IS NULL THEN
    UPDATE commerce.order_attention SET eligible_at=moment,eligibility_generation=eligibility_generation+1
     WHERE order_id=target RETURNING * INTO a;
   END IF;
   INSERT INTO commerce.order_attention_events(order_id,policy_version,kind,due_at,generation)
   SELECT target,a.policy_version,k.kind,k.due_at,a.eligibility_generation FROM (VALUES
    ('store_reminder'::text,a.eligible_at+make_interval(secs=>p.reminder_seconds)),
    ('accept_escalation'::text,a.eligible_at+make_interval(secs=>p.accept_escalation_seconds))
   ) k(kind,due_at) WHERE k.due_at<=moment
   ON CONFLICT(order_id,kind,generation) DO NOTHING;
  ELSE
   UPDATE commerce.order_attention SET eligible_at=NULL WHERE order_id=target;
   UPDATE commerce.order_attention_events SET state='suppressed' WHERE order_id=target
    AND kind IN ('store_reminder','accept_escalation') AND state='pending';
  END IF;
 END IF;
 IF o.status='ready' AND o.handover_method='pickup' AND a.pickup_ready_at IS NOT NULL
  AND a.policy_version IS NOT NULL AND a.pickup_ready_at+make_interval(secs=>p.pickup_escalation_seconds)<=moment THEN
  INSERT INTO commerce.order_attention_events(order_id,policy_version,kind,due_at)
   VALUES(target,a.policy_version,'pickup_escalation',a.pickup_ready_at+make_interval(secs=>p.pickup_escalation_seconds))
   ON CONFLICT(order_id,kind,generation) DO NOTHING;
 END IF;
 FOR e IN SELECT id FROM commerce.order_attention_events WHERE order_id=target AND state='pending' ORDER BY id LOOP
  PERFORM commerce.lock_order_attention_event(e.id);
 END LOOP;
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',v.id,'orderId',o.id,'storeId',o.store_id,
  'customerId',o.customer_person_id,'kind',v.kind,'policyVersion',v.policy_version,'dueAt',v.due_at) ORDER BY v.id),'[]'::jsonb)
 INTO result FROM commerce.order_attention_events v WHERE v.order_id=target AND v.state='pending';
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.evaluate_order_attention(target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.evaluate_order_attention(target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.finish_order_attention_event(event_id bigint) RETURNS boolean
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF NOT commerce.lock_order_attention_event(event_id) THEN RETURN false; END IF;
 UPDATE commerce.order_attention_events SET state='done' WHERE id=event_id AND state='pending';
 RETURN true;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.finish_order_attention_event(event_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.finish_order_attention_event(event_id bigint) TO scope_runtime;

-- Operators can inspect a captured policy or identify an order with no policy.
-- Historical orders are never assigned the current policy retroactively.
-- +goose StatementBegin
CREATE FUNCTION commerce.operator_order_attention_status(subject uuid,target bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE o commerce.orders%ROWTYPE; a commerce.order_attention%ROWTYPE; p commerce.order_attention_policies%ROWTYPE;
BEGIN
 IF commerce.operator_order_attention_actor(subject) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF target IS NULL OR target NOT BETWEEN 1 AND 9007199254740991 THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO o FROM commerce.orders WHERE id=target;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO a FROM commerce.order_attention WHERE order_id=target;
 IF a.policy_version IS NOT NULL THEN
  SELECT * INTO STRICT p FROM commerce.order_attention_policies WHERE version=a.policy_version;
 END IF;
 RETURN jsonb_build_object('orderId',o.id,'policyVersion',a.policy_version,
  'eligibleAt',a.eligible_at,'pickupReadyAt',a.pickup_ready_at,
  'reminderDueAt',CASE WHEN o.status='pending' THEN a.eligible_at+make_interval(secs=>p.reminder_seconds) END,
  'acceptEscalationDueAt',CASE WHEN o.status='pending' THEN a.eligible_at+make_interval(secs=>p.accept_escalation_seconds) END,
  'pickupEscalationDueAt',CASE WHEN o.status='ready' AND o.handover_method='pickup'
    THEN a.pickup_ready_at+make_interval(secs=>p.pickup_escalation_seconds) END);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.operator_order_attention_status(subject uuid,target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.operator_order_attention_status(subject uuid,target bigint) TO scope_runtime;
