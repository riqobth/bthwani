-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION merchants.store_suspension_operator_actor(subject uuid) RETURNS bigint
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
REVOKE ALL ON FUNCTION merchants.store_suspension_operator_actor(subject uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION merchants.lock_store_suspension(store_id bigint, shared boolean) RETURNS void
 LANGUAGE plpgsql VOLATILE SET search_path TO 'pg_catalog' AS $$
DECLARE key bigint;
BEGIN
 key:=hashtextextended('bthwani.store-suspension:'||store_id::text,0);
 IF shared THEN PERFORM pg_advisory_xact_lock_shared(key);
 ELSE PERFORM pg_advisory_xact_lock(key); END IF;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.lock_store_suspension(store_id bigint, shared boolean) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION merchants.store_suspension_json(store_id bigint, revision bigint, state text, reason text) RETURNS jsonb
 LANGUAGE sql IMMUTABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('storeId',store_id,'revision',coalesce(revision,0)::text,
 'state',coalesce(state,'active'),'reason',reason);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.store_suspension_json(store_id bigint, revision bigint, state text, reason text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION merchants.operator_store_suspension(subject uuid,store_id bigint) RETURNS jsonb
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE d merchants.store_suspension_decisions%ROWTYPE;
BEGIN
 IF merchants.store_suspension_operator_actor(subject) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF NOT EXISTS(SELECT FROM merchants.stores s WHERE s.id=operator_store_suspension.store_id)
 THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO d FROM merchants.store_suspension_decisions x
 WHERE x.store_id=operator_store_suspension.store_id ORDER BY x.revision DESC LIMIT 1;
 RETURN merchants.store_suspension_json(store_id,d.revision,d.state,d.reason);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.operator_store_suspension(subject uuid,store_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.operator_store_suspension(subject uuid,store_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.set_store_suspension(subject uuid,store_id bigint,request_key uuid, expected_revision bigint,state text,reason text) RETURNS jsonb
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; d merchants.store_suspension_decisions%ROWTYPE; current_revision bigint; current_state text;
BEGIN
 actor:=merchants.store_suspension_operator_actor(subject);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
 OR expected_revision IS NULL OR expected_revision NOT BETWEEN 0 AND 9007199254740990
 OR state IS NULL OR state NOT IN ('active','suspended')
 OR reason IS NULL OR char_length(reason) NOT BETWEEN 1 AND 500 OR reason<>merchants.trim_store_suspension_reason(reason)
 OR reason ~ '[[:cntrl:]]' THEN RETURN '400'::jsonb; END IF;
 -- Lock the Store identity before the decision lock and its foreign-key check.
 PERFORM 1 FROM merchants.stores s WHERE s.id=set_store_suspension.store_id FOR KEY SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('bthwani.store-suspension.request:'||request_key::text,0));
 PERFORM merchants.lock_store_suspension(store_id,false);
 SELECT * INTO d FROM merchants.store_suspension_decisions x WHERE x.request_id=request_key;
 IF FOUND THEN
  IF (d.store_id,d.actor_id,d.revision,d.state,d.reason) IS DISTINCT FROM
    (store_id,actor,expected_revision+1,state,reason) THEN RETURN '409'::jsonb; END IF;
  RETURN merchants.store_suspension_json(d.store_id,d.revision,d.state,d.reason);
 END IF;
 SELECT x.revision,x.state INTO current_revision,current_state FROM merchants.store_suspension_decisions x
 WHERE x.store_id=set_store_suspension.store_id ORDER BY x.revision DESC LIMIT 1;
 current_revision:=coalesce(current_revision,0); current_state:=coalesce(current_state,'active');
 IF current_revision<>expected_revision OR current_state=state THEN RETURN '409'::jsonb; END IF;
 INSERT INTO merchants.store_suspension_decisions(store_id,revision,request_id,actor_id,state,reason)
 VALUES(store_id,current_revision+1,request_key,actor,state,reason) RETURNING * INTO d;
 RETURN merchants.store_suspension_json(d.store_id,d.revision,d.state,d.reason);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.set_store_suspension(subject uuid,store_id bigint,request_key uuid, expected_revision bigint,state text,reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION merchants.set_store_suspension(subject uuid,store_id bigint,request_key uuid, expected_revision bigint,state text,reason text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION merchants.require_store_order_eligibility(store_id bigint) RETURNS void
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE current_state text;
BEGIN
 PERFORM merchants.lock_store_suspension(store_id,true);
 SELECT d.state INTO current_state FROM merchants.store_suspension_decisions d
 WHERE d.store_id=require_store_order_eligibility.store_id ORDER BY d.revision DESC LIMIT 1;
 IF current_state='suspended' THEN RAISE EXCEPTION 'Store suspended' USING ERRCODE='BS001'; END IF;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.require_store_order_eligibility(store_id bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION merchants.preserve_store_suspension_decision() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 RAISE EXCEPTION 'Store suspension decisions are immutable' USING ERRCODE='23514';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION merchants.preserve_store_suspension_decision() FROM PUBLIC;
