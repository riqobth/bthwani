-- +goose Up
CREATE TABLE support.escalations (
 case_id bigint PRIMARY KEY REFERENCES support.cases(id),
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 request_id uuid NOT NULL,
 reason text NOT NULL CHECK (char_length(reason) BETWEEN 1 AND 1000 AND reason=btrim(reason) AND reason !~ '[[:cntrl:]]'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
REVOKE ALL ON support.escalations FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION support.escalation_json(e support.escalations) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('caseId',e.case_id,'actorId',e.actor_id,'reason',e.reason,'createdAt',e.created_at);
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION support.read_escalation(subject uuid,target bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
-- +goose StatementBegin
CREATE FUNCTION support.escalate(subject uuid,target bigint,key uuid,explanation text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION support.operator_queue(subject uuid,before_id bigint,filter_state text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE v_actor bigint; result jsonb;
BEGIN
 v_actor:=support.actor(subject,true);
 IF v_actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF filter_state IS NULL OR filter_state NOT IN ('all','open','resolved','escalated') THEN RETURN '400'::jsonb; END IF;
 WITH activity AS (
  SELECT m.case_id,max(m.id) AS latest FROM support.messages m JOIN support.cases c ON c.id=m.case_id
  WHERE filter_state='all' OR c.state=filter_state OR
   (filter_state='escalated' AND c.state='open' AND EXISTS(SELECT 1 FROM support.escalations e WHERE e.case_id=c.id))
  GROUP BY m.case_id
 ), page AS MATERIALIZED (
  SELECT c AS item,a.latest FROM activity a JOIN support.cases c ON c.id=a.case_id
  WHERE before_id IS NULL OR a.latest<before_id ORDER BY a.latest DESC LIMIT 51
 )
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(support.case_json(p.item) ORDER BY p.latest DESC)
 FROM (SELECT * FROM page ORDER BY latest DESC LIMIT 50) p),'[]'::jsonb),'more',(SELECT count(*)>50 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.escalation_json(support.escalations),support.read_escalation(uuid,bigint),
 support.escalate(uuid,bigint,uuid,text) FROM PUBLIC,scope_runtime;
GRANT EXECUTE ON FUNCTION support.read_escalation(uuid,bigint),support.escalate(uuid,bigint,uuid,text) TO scope_runtime;
