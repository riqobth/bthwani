-- +goose Up
-- Physical return evidence is independent of order cancellation and settlement.
ALTER TABLE fulfillment.deliveries DROP CONSTRAINT deliveries_stage_check,
 ADD CONSTRAINT deliveries_stage_check CHECK(stage IN
 ('withdrawn','offered','assigned','authorized','picked_up','delivered','returned'));
CREATE TABLE fulfillment.store_custody_return_events (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 order_id bigint NOT NULL REFERENCES commerce.orders(id),
 store_id bigint NOT NULL REFERENCES merchants.stores(id),
 captain_id bigint NOT NULL REFERENCES fulfillment.captains(person_id),
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 request_id uuid NOT NULL UNIQUE CHECK(request_id<>'00000000-0000-0000-0000-000000000000'),
 action text NOT NULL CHECK(action IN ('request','confirm')),
 reason text NOT NULL CHECK(commerce.valid_order_safety_reason(reason)),
 revision bigint NOT NULL CHECK(revision BETWEEN 1 AND 9007199254740991),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(order_id,action), UNIQUE(order_id,revision)
);
-- +goose StatementBegin
CREATE FUNCTION fulfillment.preserve_store_custody_return() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN RAISE EXCEPTION 'custody return evidence is immutable' USING ERRCODE='55000'; END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.preserve_store_custody_return() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.store_custody_return_actor(subject uuid,target bigint,target_store bigint) RETURNS bigint
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE person bigint; actor bigint;
BEGIN
 SELECT p.id INTO person FROM identity.people p JOIN identity.identity_links l ON l.person_id=p.id
 WHERE l.provider_subject=subject FOR KEY SHARE OF p;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF target_store IS NULL THEN
  SELECT l.person_id INTO actor FROM identity.identity_links l
  JOIN fulfillment.deliveries d ON d.captain_id=l.person_id
  WHERE l.provider_subject=subject AND l.person_id=person AND d.order_id=target FOR SHARE OF l;
 ELSE
  SELECT l.person_id INTO actor FROM identity.identity_links l
  JOIN merchants.merchants m ON m.person_id=l.person_id AND m.state='active'
  JOIN merchants.store_owners so ON so.merchant_id=m.id
  JOIN identity.store_access_grants g ON g.store_id=so.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
  JOIN commerce.orders o ON o.store_id=so.store_id
  WHERE l.provider_subject=subject AND l.person_id=person AND o.id=target AND so.store_id=target_store
  FOR SHARE OF l,m,so,g;
 END IF;
 RETURN actor;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.store_custody_return_actor(subject uuid,target bigint,target_store bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.store_custody_return_receipt(e fulfillment.store_custody_return_events) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('orderId',e.order_id,'storeId',e.store_id,'revision',e.revision,
  'requestId',e.request_id,'action',e.action,'actorId',e.actor_id,'reason',e.reason,'createdAt',e.created_at);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.store_custody_return_receipt(e fulfillment.store_custody_return_events) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.read_store_custody_return(subject uuid,target bigint,target_store bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE o commerce.orders%ROWTYPE; req fulfillment.store_custody_return_events%ROWTYPE;
 conf fulfillment.store_custody_return_events%ROWTYPE;
BEGIN
 IF target IS NULL OR target NOT BETWEEN 1 AND 9007199254740991
 OR (target_store IS NOT NULL AND target_store NOT BETWEEN 1 AND 9007199254740991) THEN RETURN '400'::jsonb; END IF;
 IF fulfillment.store_custody_return_actor(subject,target,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO o FROM commerce.orders WHERE id=target FOR SHARE;
 IF NOT FOUND OR fulfillment.store_custody_return_actor(subject,target,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO req FROM fulfillment.store_custody_return_events WHERE order_id=target AND action='request';
 SELECT * INTO conf FROM fulfillment.store_custody_return_events WHERE order_id=target AND action='confirm';
 RETURN jsonb_build_object('orderId',target,'revision',o.revision,
 'state',CASE WHEN conf.id IS NOT NULL THEN 'returned' WHEN req.id IS NOT NULL THEN 'requested' ELSE 'none' END,
 'request',CASE WHEN req.id IS NULL THEN NULL ELSE fulfillment.store_custody_return_receipt(req) END,
 'confirmation',CASE WHEN conf.id IS NULL THEN NULL ELSE fulfillment.store_custody_return_receipt(conf) END);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.read_store_custody_return(subject uuid,target bigint,target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.read_store_custody_return(subject uuid,target bigint,target_store bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.command_store_custody_return(subject uuid,target bigint,target_store bigint,expected bigint,request_key uuid,action text,reason text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; o commerce.orders%ROWTYPE; d fulfillment.deliveries%ROWTYPE;
 e fulfillment.store_custody_return_events%ROWTYPE;
BEGIN
 IF target IS NULL OR target NOT BETWEEN 1 AND 9007199254740991 OR expected IS NULL OR expected NOT BETWEEN 1 AND 9007199254740990
 OR (target_store IS NOT NULL AND target_store NOT BETWEEN 1 AND 9007199254740991)
 OR request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'
 OR action IS NULL OR action NOT IN ('request','confirm') OR reason IS NULL OR NOT commerce.valid_order_safety_reason(reason)
 OR (action='request' AND target_store IS NOT NULL) OR (action='confirm' AND target_store IS NULL)
 THEN RETURN '400'::jsonb; END IF;
 actor:=fulfillment.store_custody_return_actor(subject,target,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('fulfillment:store-custody-return:'||request_key::text,0));
 SELECT * INTO o FROM commerce.orders WHERE id=target FOR UPDATE;
 IF NOT FOUND OR fulfillment.store_custody_return_actor(subject,target,target_store) IS DISTINCT FROM actor THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO e FROM fulfillment.store_custody_return_events WHERE request_id=request_key;
 IF FOUND THEN
  IF (e.order_id,e.actor_id,e.action,e.reason,e.revision-1)
   IS DISTINCT FROM (target,actor,action,reason,expected) THEN RETURN '409'::jsonb; END IF;
  RETURN fulfillment.store_custody_return_receipt(e);
 END IF;
 SELECT * INTO d FROM fulfillment.deliveries WHERE order_id=target FOR UPDATE;
 IF NOT FOUND OR o.revision<>expected OR o.status<>'ready' OR NOT commerce.order_safety_active(target)
 OR d.stage<>'picked_up' OR (target_store IS NOT NULL AND target_store<>o.store_id)
 OR (action='request' AND d.captain_id IS DISTINCT FROM actor)
 OR EXISTS(SELECT FROM fulfillment.store_custody_return_events x WHERE x.order_id=target AND x.action=command_store_custody_return.action)
 OR (action='confirm' AND NOT EXISTS(SELECT FROM fulfillment.store_custody_return_events x
   WHERE x.order_id=target AND x.action='request' AND x.captain_id=d.captain_id))
 THEN RETURN '409'::jsonb; END IF;
 IF action='confirm' THEN
  PERFORM fulfillment.finish_vehicle_assignment('store',target,d.reservation_id,'returned');
  UPDATE fulfillment.deliveries SET stage='returned',peak_override=false,assignment_fenced=true,
   peak_assigned_by=NULL,peak_reason=NULL WHERE order_id=target;
 END IF;
 IF commerce.advance_delivery(target,false) IS DISTINCT FROM expected+1 THEN
  RAISE EXCEPTION 'order revision changed during custody return' USING ERRCODE='40001';
 END IF;
 INSERT INTO fulfillment.store_custody_return_events(order_id,store_id,captain_id,actor_id,request_id,action,reason,revision)
 VALUES(target,o.store_id,d.captain_id,actor,request_key,action,reason,expected+1) RETURNING * INTO e;
 RETURN fulfillment.store_custody_return_receipt(e);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.command_store_custody_return(subject uuid,target bigint,target_store bigint,expected bigint,request_key uuid,action text,reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION fulfillment.command_store_custody_return(subject uuid,target bigint,target_store bigint,expected bigint,request_key uuid,action text,reason text) TO scope_runtime;
