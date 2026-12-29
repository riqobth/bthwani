-- +goose Up
-- Retain token fingerprints after replacement so an old link can never be revived.
CREATE TABLE commerce.delivery_tracking_tokens (
 token_hash text PRIMARY KEY CHECK(token_hash ~ '^[0-9a-f]{64}$'),
 order_id bigint NOT NULL REFERENCES commerce.orders(id),
 version bigint NOT NULL CHECK(version BETWEEN 1 AND 9007199254740991),
 UNIQUE(order_id,version)
);
CREATE TABLE commerce.delivery_tracking_links (
 order_id bigint PRIMARY KEY REFERENCES commerce.orders(id),
 version bigint NOT NULL CHECK(version BETWEEN 1 AND 9007199254740991),
 token_hash text NOT NULL UNIQUE REFERENCES commerce.delivery_tracking_tokens(token_hash),
 expires_at timestamptz NOT NULL CHECK(isfinite(expires_at)),
 revoked_at timestamptz,
 created_by bigint NOT NULL REFERENCES identity.people(id)
);

-- +goose StatementBegin
CREATE FUNCTION commerce.delivery_tracking_actor(subject uuid,target bigint) RETURNS bigint
 LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT i.person_id FROM identity.identity_links i JOIN commerce.orders o ON o.customer_person_id=i.person_id
 WHERE i.provider_subject=subject AND o.id=target FOR SHARE OF i;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.delivery_tracking_actor(subject uuid,target bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.delivery_tracking_state(l commerce.delivery_tracking_links) RETURNS jsonb
 LANGUAGE sql VOLATILE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('version',l.version,'expiresAt',l.expires_at,
  'active',l.revoked_at IS NULL AND l.expires_at>clock_timestamp());
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.delivery_tracking_state(l commerce.delivery_tracking_links) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.read_delivery_tracking(subject uuid,target bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE l commerce.delivery_tracking_links%ROWTYPE;
BEGIN
 IF commerce.delivery_tracking_actor(subject,target) IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO l FROM commerce.delivery_tracking_links WHERE order_id=target;
 IF NOT FOUND THEN RETURN jsonb_build_object('version',0,'expiresAt',NULL,'active',false); END IF;
 RETURN commerce.delivery_tracking_state(l);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.read_delivery_tracking(subject uuid,target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.read_delivery_tracking(subject uuid,target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.change_delivery_tracking(subject uuid,target bigint,expected bigint,hash text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; o commerce.orders%ROWTYPE; l commerce.delivery_tracking_links%ROWTYPE;
BEGIN
 actor:=commerce.delivery_tracking_actor(subject,target);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF expected IS NULL OR expected NOT BETWEEN 0 AND 9007199254740990
  OR (hash IS NOT NULL AND hash !~ '^[0-9a-f]{64}$') THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO o FROM commerce.orders WHERE id=target FOR UPDATE;
 SELECT * INTO l FROM commerce.delivery_tracking_links WHERE order_id=target FOR UPDATE;
 IF FOUND AND l.version=expected+1 AND l.created_by=actor AND
  ((hash IS NOT NULL AND l.token_hash=hash AND l.revoked_at IS NULL AND l.expires_at>clock_timestamp())
    OR (hash IS NULL AND l.revoked_at IS NOT NULL)) THEN RETURN commerce.delivery_tracking_state(l); END IF;
 IF coalesce(l.version,0)<>expected THEN RETURN '409'::jsonb; END IF;
 IF hash IS NULL THEN
  IF l.version IS NULL THEN RETURN '409'::jsonb; END IF;
  UPDATE commerce.delivery_tracking_links SET version=version+1,revoked_at=clock_timestamp(),created_by=actor
   WHERE order_id=target RETURNING * INTO l;
 ELSE
  IF o.status<>'ready' OR o.handover_method IS DISTINCT FROM 'delivery' OR commerce.order_safety_active(target)
   OR NOT EXISTS(SELECT FROM fulfillment.deliveries d WHERE d.order_id=target AND d.stage IN ('authorized','picked_up'))
   THEN RETURN '409'::jsonb; END IF;
  INSERT INTO commerce.delivery_tracking_tokens(token_hash,order_id,version) VALUES(hash,target,expected+1)
   ON CONFLICT(token_hash) DO NOTHING;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  INSERT INTO commerce.delivery_tracking_links(order_id,version,token_hash,expires_at,created_by)
   VALUES(target,expected+1,hash,clock_timestamp()+interval '1 hour',actor)
   ON CONFLICT(order_id) DO UPDATE SET version=excluded.version,token_hash=excluded.token_hash,
    expires_at=excluded.expires_at,created_by=excluded.created_by,revoked_at=NULL RETURNING * INTO l;
 END IF;
 RETURN commerce.delivery_tracking_state(l);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.change_delivery_tracking(subject uuid,target bigint,expected bigint,hash text) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.change_delivery_tracking(subject uuid,target bigint,expected bigint,hash text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.public_delivery_tracking(hash text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result jsonb;
BEGIN
 IF hash IS NULL OR hash !~ '^[0-9a-f]{64}$' THEN RETURN '404'::jsonb; END IF;
 -- Lock the order before evaluating current state, including concurrent safety holds.
 PERFORM 1 FROM commerce.orders o JOIN commerce.delivery_tracking_links l ON l.order_id=o.id
  WHERE l.token_hash=hash FOR SHARE OF o;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT jsonb_build_object('stage',CASE WHEN o.status='completed' AND d.stage='delivered' THEN 'delivered'
   WHEN o.status='ready' AND d.stage='picked_up' THEN 'in_transit'
   WHEN o.status='ready' AND d.stage='authorized' THEN 'assigned' END,'expiresAt',l.expires_at)
 INTO result FROM commerce.delivery_tracking_links l JOIN commerce.orders o ON o.id=l.order_id
 JOIN fulfillment.deliveries d ON d.order_id=o.id
 WHERE l.token_hash=hash AND l.revoked_at IS NULL AND l.expires_at>clock_timestamp()
  AND o.handover_method='delivery' AND NOT commerce.order_safety_active(o.id)
  AND ((o.status='ready' AND d.stage IN ('authorized','picked_up')) OR (o.status='completed' AND d.stage='delivered'));
 RETURN coalesce(result,'404'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.public_delivery_tracking(hash text) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.public_delivery_tracking(hash text) TO scope_runtime;
