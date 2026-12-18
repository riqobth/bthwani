-- +goose Up
ALTER TABLE support.cases ADD COLUMN resolution text
 CHECK (resolution IS NULL OR (state='resolved' AND char_length(resolution) BETWEEN 1 AND 1000
 AND resolution=btrim(resolution) AND resolution !~ '[[:cntrl:]]'));
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION support.case_json(c support.cases) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('id',c.id,'orderId',c.order_id,'subject',c.subject,'state',c.state,
 'createdAt',c.created_at,'resolution',c.resolution,
 'latestMessageId',(SELECT max(m.id) FROM support.messages m WHERE m.case_id=c.id));
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION support.resolve(subject uuid, target bigint, explanation text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE v_actor bigint; c support.cases%ROWTYPE;
BEGIN
 v_actor:=support.actor(subject,true);
 IF v_actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF explanation IS NULL OR char_length(explanation) NOT BETWEEN 1 AND 1000 OR
 explanation<>btrim(explanation) OR explanation ~ '[[:cntrl:]]' THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO c FROM support.cases WHERE id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF c.state='resolved' THEN
  IF c.resolution IS DISTINCT FROM explanation THEN RETURN '409'::jsonb; END IF;
 ELSE
  UPDATE support.cases SET state='resolved',resolved_by=v_actor,resolved_at=clock_timestamp(),resolution=explanation
  WHERE id=target RETURNING * INTO c;
 END IF;
 RETURN support.case_json(c);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.resolve(uuid,bigint,text) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION support.resolve(uuid,bigint) FROM scope_runtime;
GRANT EXECUTE ON FUNCTION support.resolve(uuid,bigint,text) TO scope_runtime;
