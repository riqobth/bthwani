-- +goose Up
CREATE TABLE support.internal_notes (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 case_id bigint NOT NULL REFERENCES support.cases(id),
 operator_id bigint NOT NULL REFERENCES identity.people(id),
 request_id uuid NOT NULL,
 body text NOT NULL CHECK (char_length(body) BETWEEN 1 AND 1000 AND body=btrim(body) AND body !~ '[[:cntrl:]]'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(case_id,operator_id,request_id)
);
CREATE INDEX support_internal_notes_page_idx ON support.internal_notes(case_id,id DESC);
REVOKE ALL ON support.internal_notes FROM PUBLIC,scope_runtime;
REVOKE ALL ON SEQUENCE support.internal_notes_id_seq FROM PUBLIC,scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION support.note_json(n support.internal_notes) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('id',n.id,'body',n.body,'createdAt',n.created_at);
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION support.read_notes(subject uuid,target bigint,before_id bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE v_actor bigint; result jsonb;
BEGIN
 v_actor:=support.actor(subject,true);
 IF v_actor IS NULL OR NOT EXISTS(SELECT 1 FROM support.cases WHERE id=target) THEN RETURN '404'::jsonb; END IF;
 WITH page AS MATERIALIZED (SELECT * FROM support.internal_notes WHERE case_id=target
 AND (before_id IS NULL OR id<before_id) ORDER BY id DESC LIMIT 51)
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(support.note_json(p::support.internal_notes) ORDER BY id DESC)
 FROM (SELECT * FROM page ORDER BY id DESC LIMIT 50) p),'[]'::jsonb),'more',(SELECT count(*)>50 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION support.add_note(subject uuid,target bigint,key uuid,message text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE v_actor bigint; c support.cases%ROWTYPE; n support.internal_notes%ROWTYPE;
BEGIN
 v_actor:=support.actor(subject,true);
 IF v_actor IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO c FROM support.cases WHERE id=target FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF key IS NULL OR key='00000000-0000-0000-0000-000000000000' OR message IS NULL OR
 char_length(message) NOT BETWEEN 1 AND 1000 OR message<>btrim(message) OR message ~ '[[:cntrl:]]' THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO n FROM support.internal_notes WHERE case_id=target AND operator_id=v_actor AND request_id=key;
 IF FOUND THEN
  IF n.body<>message THEN RETURN '409'::jsonb; END IF;
 ELSE
  IF c.state<>'open' THEN RETURN '409'::jsonb; END IF;
  INSERT INTO support.internal_notes(case_id,operator_id,request_id,body) VALUES(target,v_actor,key,message) RETURNING * INTO n;
 END IF;
 RETURN support.note_json(n);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.note_json(support.internal_notes),support.read_notes(uuid,bigint,bigint),
 support.add_note(uuid,bigint,uuid,text) FROM PUBLIC,scope_runtime;
GRANT EXECUTE ON FUNCTION support.read_notes(uuid,bigint,bigint),support.add_note(uuid,bigint,uuid,text) TO scope_runtime;
