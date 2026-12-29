-- +goose Up
-- Receipts reference Commerce events. Store read state belongs to each person.
CREATE TABLE notifications.order_attention_receipts (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY CHECK(id<=9007199254740991),
 event_id bigint NOT NULL UNIQUE REFERENCES commerce.order_attention_events(id),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE notifications.order_attention_reads (
 receipt_id bigint NOT NULL REFERENCES notifications.order_attention_receipts(id),
 person_id bigint NOT NULL REFERENCES identity.people(id),
 read_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(receipt_id,person_id)
);

-- +goose StatementBegin
CREATE FUNCTION notifications.record_order_attention(target_event bigint) RETURNS boolean
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE k text;
BEGIN
 IF NOT commerce.lock_order_attention_event(target_event) THEN RETURN false; END IF;
 SELECT kind INTO k FROM commerce.order_attention_events WHERE id=target_event;
 IF k NOT IN ('store_reminder','pickup_ready') THEN RETURN false; END IF;
 INSERT INTO notifications.order_attention_receipts(event_id) VALUES(target_event) ON CONFLICT(event_id) DO NOTHING;
 RETURN true;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.record_order_attention(target_event bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.record_order_attention(target_event bigint) TO scope_runtime;

-- A merchant must retain a current Store grant. A Customer sees only their
-- own pickup notifications. The same check is used for reads and acknowledgements.
-- +goose StatementBegin
CREATE FUNCTION notifications.order_attention_actor(subject uuid,target_store bigint) RETURNS bigint
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint;
BEGIN
 IF target_store IS NULL THEN
  SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 ELSE
  SELECT m.person_id INTO actor FROM merchants.store_owners so
   JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
   JOIN identity.identity_links l ON l.person_id=m.person_id
   JOIN identity.store_access_grants g ON g.store_id=so.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
   WHERE so.store_id=target_store AND l.provider_subject=subject FOR SHARE OF so,m,l,g;
 END IF;
 RETURN actor;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.order_attention_actor(subject uuid,target_store bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION notifications.order_attention_json(r notifications.order_attention_receipts,actor bigint) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('id',r.id,'orderId',e.order_id,'storeId',o.store_id,'kind',e.kind,
  'policyVersion',e.policy_version,'dueAt',e.due_at,'createdAt',r.created_at,
  'read',EXISTS(SELECT FROM notifications.order_attention_reads x WHERE x.receipt_id=r.id AND x.person_id=actor))
 FROM commerce.order_attention_events e JOIN commerce.orders o ON o.id=e.order_id WHERE e.id=r.event_id;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.order_attention_json(r notifications.order_attention_receipts,actor bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION notifications.order_attention_history(subject uuid,target_store bigint,before_id bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; result jsonb;
BEGIN
 IF (target_store IS NOT NULL AND target_store NOT BETWEEN 1 AND 9007199254740991)
  OR (before_id IS NOT NULL AND before_id NOT BETWEEN 1 AND 9007199254740991) THEN RETURN '400'::jsonb; END IF;
 actor:=notifications.order_attention_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 WITH page AS MATERIALIZED (
  SELECT r AS item,r.id FROM notifications.order_attention_receipts r
   JOIN commerce.order_attention_events e ON e.id=r.event_id JOIN commerce.orders o ON o.id=e.order_id
  WHERE (before_id IS NULL OR r.id<before_id) AND
   ((target_store IS NULL AND e.kind='pickup_ready' AND o.customer_person_id=actor)
    OR (target_store IS NOT NULL AND e.kind='store_reminder' AND o.store_id=target_store))
   AND commerce.order_attention_visible(e.id)
  ORDER BY r.id DESC LIMIT 21
 )
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(notifications.order_attention_json(p.item,actor) ORDER BY p.id DESC)
   FROM (SELECT * FROM page ORDER BY id DESC LIMIT 20) p),'[]'::jsonb),
   'more',(SELECT count(*)>20 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.order_attention_history(subject uuid,target_store bigint,before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.order_attention_history(subject uuid,target_store bigint,before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.read_order_attention(subject uuid,target_store bigint,target bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; r notifications.order_attention_receipts%ROWTYPE;
BEGIN
 IF target IS NULL OR target NOT BETWEEN 1 AND 9007199254740991
  OR (target_store IS NOT NULL AND target_store NOT BETWEEN 1 AND 9007199254740991) THEN RETURN '400'::jsonb; END IF;
 actor:=notifications.order_attention_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT r0.* INTO r FROM notifications.order_attention_receipts r0
  JOIN commerce.order_attention_events e ON e.id=r0.event_id JOIN commerce.orders o ON o.id=e.order_id
  WHERE r0.id=target AND
   ((target_store IS NULL AND e.kind='pickup_ready' AND o.customer_person_id=actor)
    OR (target_store IS NOT NULL AND e.kind='store_reminder' AND o.store_id=target_store))
   AND commerce.order_attention_visible(e.id);
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 INSERT INTO notifications.order_attention_reads(receipt_id,person_id) VALUES(r.id,actor) ON CONFLICT DO NOTHING;
 RETURN notifications.order_attention_json(r,actor);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.read_order_attention(subject uuid,target_store bigint,target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.read_order_attention(subject uuid,target_store bigint,target bigint) TO scope_runtime;
