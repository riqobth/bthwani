-- +goose Up
-- System-origin escalations have no fabricated Customer or Operator author.
CREATE TABLE support.order_attention_escalations (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY CHECK(id<=9007199254740991),
 event_id bigint NOT NULL UNIQUE REFERENCES commerce.order_attention_events(id),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 resolved_at timestamptz,
 resolved_by bigint REFERENCES identity.people(id),
 resolution_key uuid,
 reason text,
 CHECK((resolved_at IS NULL AND resolved_by IS NULL AND resolution_key IS NULL AND reason IS NULL)
  OR (resolved_at IS NOT NULL AND resolved_by IS NOT NULL AND resolution_key IS NOT NULL
      AND reason IS NOT NULL AND char_length(reason) BETWEEN 1 AND 1000))
);

-- +goose StatementBegin
CREATE FUNCTION support.record_order_attention(target_event bigint) RETURNS boolean
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE k text;
BEGIN
 IF NOT commerce.lock_order_attention_event(target_event) THEN RETURN false; END IF;
 SELECT kind INTO k FROM commerce.order_attention_events WHERE id=target_event;
 IF k NOT IN ('accept_escalation','pickup_escalation') THEN RETURN false; END IF;
 INSERT INTO support.order_attention_escalations(event_id) VALUES(target_event) ON CONFLICT(event_id) DO NOTHING;
 RETURN true;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.record_order_attention(target_event bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION support.record_order_attention(target_event bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.order_attention_json(r support.order_attention_escalations) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('id',r.id,'orderId',e.order_id,'storeId',o.store_id,'kind',e.kind,
  'policyVersion',e.policy_version,'dueAt',e.due_at,'createdAt',r.created_at,
  'state',CASE WHEN r.resolved_at IS NULL THEN 'open' ELSE 'resolved' END,
  'active',r.resolved_at IS NULL AND commerce.order_attention_visible(e.id),'resolvedAt',r.resolved_at,
  'resolvedBy',r.resolved_by,'reason',r.reason)
 FROM commerce.order_attention_events e JOIN commerce.orders o ON o.id=e.order_id WHERE e.id=r.event_id;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.order_attention_json(r support.order_attention_escalations) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION support.order_attention_queue(subject uuid,before_id bigint,filter_state text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; result jsonb;
BEGIN
 actor:=support.actor(subject,true);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF filter_state IS NULL OR filter_state NOT IN ('open','resolved','all')
  OR (before_id IS NOT NULL AND before_id NOT BETWEEN 1 AND 9007199254740991) THEN RETURN '400'::jsonb; END IF;
 WITH page AS MATERIALIZED (
  SELECT r AS item,r.id FROM support.order_attention_escalations r
  WHERE (before_id IS NULL OR r.id<before_id) AND (filter_state='all'
   OR (filter_state='resolved' AND r.resolved_at IS NOT NULL)
   OR (filter_state='open' AND r.resolved_at IS NULL AND commerce.order_attention_visible(r.event_id)))
  ORDER BY r.id DESC LIMIT 21
 )
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(support.order_attention_json(p.item) ORDER BY p.id DESC)
  FROM (SELECT * FROM page ORDER BY id DESC LIMIT 20) p),'[]'::jsonb),'more',(SELECT count(*)>20 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.order_attention_queue(subject uuid,before_id bigint,filter_state text) FROM PUBLIC;
GRANT ALL ON FUNCTION support.order_attention_queue(subject uuid,before_id bigint,filter_state text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.read_order_attention(subject uuid,target bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; r support.order_attention_escalations%ROWTYPE;
BEGIN
 actor:=support.actor(subject,true);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF target IS NULL OR target NOT BETWEEN 1 AND 9007199254740991 THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO r FROM support.order_attention_escalations WHERE id=target;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 RETURN support.order_attention_json(r);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.read_order_attention(subject uuid,target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION support.read_order_attention(subject uuid,target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.resolve_order_attention(subject uuid,target bigint,request_key uuid,reason text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; r support.order_attention_escalations%ROWTYPE; order_id bigint;
BEGIN
 actor:=support.actor(subject,true);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF target IS NULL OR target NOT BETWEEN 1 AND 9007199254740991 OR request_key IS NULL
  OR request_key='00000000-0000-0000-0000-000000000000' OR reason IS NULL OR char_length(reason) NOT BETWEEN 1 AND 1000
  OR reason<>btrim(reason) OR reason ~ '[[:cntrl:]]' THEN RETURN '400'::jsonb; END IF;
 SELECT e.order_id INTO order_id FROM support.order_attention_escalations s
  JOIN commerce.order_attention_events e ON e.id=s.event_id WHERE s.id=target;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 -- Serialize with Commerce transitions before locking the Support record.
 PERFORM 1 FROM commerce.orders o WHERE o.id=order_id FOR SHARE;
 SELECT * INTO r FROM support.order_attention_escalations WHERE id=target FOR UPDATE;
 IF r.resolved_at IS NOT NULL THEN
  IF r.resolved_by<>actor OR r.resolution_key<>request_key OR r.reason<>reason THEN RETURN '409'::jsonb; END IF;
 ELSE
  IF NOT commerce.order_attention_visible(r.event_id) THEN RETURN '409'::jsonb; END IF;
  UPDATE support.order_attention_escalations s SET resolved_at=clock_timestamp(),resolved_by=actor,
   resolution_key=request_key,reason=resolve_order_attention.reason WHERE s.id=target RETURNING * INTO r;
 END IF;
 RETURN support.order_attention_json(r);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.resolve_order_attention(subject uuid,target bigint,request_key uuid,reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION support.resolve_order_attention(subject uuid,target bigint,request_key uuid,reason text) TO scope_runtime;
