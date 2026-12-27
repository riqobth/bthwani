-- +goose Up
SET LOCAL check_function_bodies = off;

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
