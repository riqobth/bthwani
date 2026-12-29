-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION commerce.order_safety_immutable() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN RAISE EXCEPTION 'order safety receipts are immutable' USING ERRCODE='55000'; END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.order_safety_immutable() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.order_safety_active(target bigint) RETURNS boolean
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT coalesce((SELECT c.action='hold' FROM commerce.order_safety_commands c
   WHERE c.order_id=target ORDER BY c.version DESC LIMIT 1),false);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.order_safety_active(target bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.order_safety_receipt(c commerce.order_safety_commands) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('orderId',c.order_id,'version',c.version,
  'requestId',c.request_id,'actorId',c.actor_id,'action',c.action,'reason',c.reason,
  'orderRevision',c.order_revision,'createdAt',c.created_at);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.order_safety_receipt(c commerce.order_safety_commands) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.order_safety_operator_actor(subject uuid) RETURNS bigint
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
REVOKE ALL ON FUNCTION commerce.order_safety_operator_actor(subject uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.participant_order_safety(subject uuid,target bigint) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF target IS NULL OR target NOT BETWEEN 1 AND 9007199254740991 THEN RETURN '400'::jsonb; END IF;
 IF NOT EXISTS(SELECT FROM commerce.customer_orders o WHERE o.provider_subject=subject AND o.id=target)
 AND NOT EXISTS(SELECT FROM commerce.store_orders o WHERE o.provider_subject=subject AND o.id=target)
 AND NOT EXISTS(SELECT FROM fulfillment.captain_board b WHERE b.provider_subject=subject AND b.order_id=target)
 THEN RETURN '404'::jsonb; END IF;
 RETURN jsonb_build_object('orderId',target,'active',commerce.order_safety_active(target));
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.participant_order_safety(subject uuid,target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.participant_order_safety(subject uuid,target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.operator_order_safety(subject uuid,target bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE c commerce.order_safety_commands%ROWTYPE;
BEGIN
 IF commerce.order_safety_operator_actor(subject) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF target IS NULL OR target NOT BETWEEN 1 AND 9007199254740991 THEN RETURN '400'::jsonb; END IF;
 PERFORM 1 FROM commerce.orders WHERE id=target FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO c FROM commerce.order_safety_commands WHERE order_id=target ORDER BY version DESC LIMIT 1;
 RETURN jsonb_build_object('orderId',target,'active',coalesce(c.action='hold',false),
  'version',coalesce(c.version,0),'reviewed',coalesce(c.action='hold' AND EXISTS(SELECT FROM support.order_safety_resolutions r WHERE r.hold_id=c.id),false),'receipt',CASE WHEN c.id IS NULL THEN NULL ELSE commerce.order_safety_receipt(c) END);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.operator_order_safety(subject uuid,target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.operator_order_safety(subject uuid,target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.command_order_safety(subject uuid,target bigint,expected bigint,request_key uuid,action text,reason text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; o commerce.orders%ROWTYPE; c commerce.order_safety_commands%ROWTYPE;
 current_version bigint; is_active boolean;
BEGIN
 actor:=commerce.order_safety_operator_actor(subject);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF target IS NULL OR target NOT BETWEEN 1 AND 9007199254740991 OR expected IS NULL OR expected NOT BETWEEN 0 AND 9007199254740990
  OR request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000' OR action IS NULL
  OR action NOT IN ('hold','release') OR reason IS NULL OR NOT commerce.valid_order_safety_reason(reason) THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('commerce:order-safety:'||request_key::text,0));
 PERFORM 1 FROM identity.people WHERE id=actor FOR KEY SHARE;
 SELECT * INTO o FROM commerce.orders WHERE id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO c FROM commerce.order_safety_commands WHERE request_id=request_key;
 IF FOUND THEN
  IF (c.order_id,c.version-1,c.actor_id,c.action,c.reason)
   IS DISTINCT FROM (target,expected,actor,action,reason) THEN RETURN '409'::jsonb; END IF;
  RETURN commerce.order_safety_receipt(c);
 END IF;
 SELECT version, a.action='hold' INTO current_version,is_active FROM commerce.order_safety_commands a
  WHERE a.order_id=target ORDER BY version DESC LIMIT 1;
 IF coalesce(current_version,0)<>expected OR coalesce(is_active,false)=(action='hold')
  OR (action='hold' AND o.status NOT IN ('pending','accepted','ready'))
  OR o.revision>=9007199254740991 THEN RETURN '409'::jsonb; END IF;
 IF action='release' AND NOT EXISTS (
  SELECT FROM commerce.order_safety_commands h JOIN support.order_safety_resolutions r ON r.hold_id=h.id
  WHERE h.order_id=target AND h.version=current_version AND h.action='hold'
 ) THEN RETURN '409'::jsonb; END IF;
 UPDATE commerce.orders SET revision=revision+1 WHERE id=target;
 INSERT INTO commerce.order_safety_commands(order_id,version,request_id,actor_id,action,reason,order_revision)
 VALUES(target,expected+1,request_key,actor,action,reason,o.revision+1) RETURNING * INTO c;
 IF action='hold' THEN
  -- Internal Support owner operation. The reference is the actual system event.
  PERFORM support.record_order_safety(c.id);
 END IF;
 RETURN commerce.order_safety_receipt(c);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.command_order_safety(subject uuid,target bigint,expected bigint,request_key uuid,action text,reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.command_order_safety(subject uuid,target bigint,expected bigint,request_key uuid,action text,reason text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.guard_order_safety_progress() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF NEW.status IS DISTINCT FROM OLD.status AND NEW.status IN ('accepted','ready','completed')
 AND commerce.order_safety_active(NEW.id) THEN
 RAISE EXCEPTION 'order is under safety hold' USING ERRCODE='BS002'; END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.guard_order_safety_progress() FROM PUBLIC;
