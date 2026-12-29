-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION support.record_order_safety(target bigint) RETURNS void
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF NOT EXISTS(SELECT FROM commerce.order_safety_commands WHERE id=target AND action='hold') THEN
  RAISE EXCEPTION 'invalid safety event' USING ERRCODE='23514'; END IF;
 INSERT INTO support.order_safety_escalations(hold_id) VALUES(target) ON CONFLICT DO NOTHING;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.record_order_safety(target bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION support.order_safety_json(target bigint) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('id',c.id,'orderId',c.order_id,'version',c.version,
 'reason',c.reason,'createdAt',s.created_at,'active',coalesce((SELECT x.id=c.id AND x.action='hold' FROM commerce.order_safety_commands x WHERE x.order_id=c.order_id ORDER BY x.version DESC LIMIT 1),false),
 'state',CASE WHEN r.hold_id IS NULL THEN 'open' ELSE 'resolved' END,
 'resolvedAt',r.resolved_at,'resolvedBy',r.actor_id,'resolution',r.reason)
 FROM support.order_safety_escalations s JOIN commerce.order_safety_commands c ON c.id=s.hold_id
 LEFT JOIN support.order_safety_resolutions r ON r.hold_id=s.hold_id WHERE s.hold_id=target;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.order_safety_json(target bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION support.read_order_safety(subject uuid,target bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result jsonb;
BEGIN
 IF support.actor(subject,true) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF target IS NULL OR target NOT BETWEEN 1 AND 9007199254740991 THEN RETURN '400'::jsonb; END IF;
 result:=support.order_safety_json(target);
 RETURN coalesce(result,'404'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.read_order_safety(subject uuid,target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION support.read_order_safety(subject uuid,target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.order_safety_queue(subject uuid,before_id bigint,filter_state text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result jsonb;
BEGIN
 IF support.actor(subject,true) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF filter_state IS NULL OR filter_state NOT IN ('open','resolved','all')
 OR (before_id IS NOT NULL AND before_id NOT BETWEEN 1 AND 9007199254740991) THEN RETURN '400'::jsonb; END IF;
 WITH page AS MATERIALIZED (
 SELECT s.hold_id FROM support.order_safety_escalations s LEFT JOIN support.order_safety_resolutions r USING(hold_id)
 WHERE (before_id IS NULL OR s.hold_id<before_id) AND (filter_state='all' OR
 (filter_state='open' AND r.hold_id IS NULL) OR (filter_state='resolved' AND r.hold_id IS NOT NULL))
 ORDER BY s.hold_id DESC LIMIT 21)
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(support.order_safety_json(p.hold_id) ORDER BY p.hold_id DESC)
 FROM (SELECT * FROM page ORDER BY hold_id DESC LIMIT 20) p),'[]'::jsonb),'more',(SELECT count(*)>20 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.order_safety_queue(subject uuid,before_id bigint,filter_state text) FROM PUBLIC;
GRANT ALL ON FUNCTION support.order_safety_queue(subject uuid,before_id bigint,filter_state text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.resolve_order_safety(subject uuid,target bigint,request_key uuid,reason text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; order_id bigint; r support.order_safety_resolutions%ROWTYPE;
BEGIN
 actor:=support.order_safety_actor(subject);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF target IS NULL OR target NOT BETWEEN 1 AND 9007199254740991 OR request_key IS NULL
 OR request_key='00000000-0000-0000-0000-000000000000' OR reason IS NULL OR NOT commerce.valid_order_safety_reason(reason) THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('support:order-safety-resolution:'||request_key::text,0));
 SELECT c.order_id INTO order_id FROM support.order_safety_escalations s
 JOIN commerce.order_safety_commands c ON c.id=s.hold_id WHERE s.hold_id=target;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM commerce.orders o WHERE o.id=order_id FOR SHARE;
 PERFORM 1 FROM support.order_safety_escalations e WHERE e.hold_id=target FOR UPDATE;
 PERFORM 1 FROM identity.people WHERE id=actor FOR KEY SHARE;
 SELECT * INTO r FROM support.order_safety_resolutions WHERE request_id=request_key OR hold_id=target;
 IF FOUND THEN
 IF (r.hold_id,r.request_id,r.actor_id,r.reason) IS DISTINCT FROM (target,request_key,actor,reason)
 THEN RETURN '409'::jsonb; END IF;
 ELSE
 INSERT INTO support.order_safety_resolutions(hold_id,request_id,actor_id,reason) VALUES(target,request_key,actor,reason);
 END IF;
 RETURN support.order_safety_json(target);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.resolve_order_safety(subject uuid,target bigint,request_key uuid,reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION support.resolve_order_safety(subject uuid,target bigint,request_key uuid,reason text) TO scope_runtime;


-- +goose StatementBegin
CREATE FUNCTION support.preserve_order_safety_evidence() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN RAISE EXCEPTION 'order safety receipts are immutable' USING ERRCODE='55000'; END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.preserve_order_safety_evidence() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION support.order_safety_actor(subject uuid) RETURNS bigint
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE person bigint; actor bigint;
BEGIN
 SELECT p.id INTO person FROM identity.people p JOIN identity.identity_links l ON l.person_id=p.id
 WHERE l.provider_subject=subject FOR KEY SHARE OF p;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT o.person_id INTO actor FROM identity.identity_links l JOIN operators.operators o
 ON o.person_id=l.person_id AND o.state='active'
 WHERE l.provider_subject=subject AND l.person_id=person FOR SHARE OF l,o;
 RETURN actor;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.order_safety_actor(subject uuid) FROM PUBLIC;
