-- +goose Up
-- Service correspondence is private to the request owner and active Operators.
CREATE TABLE logistics.service_correspondence_messages (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 request_id bigint NOT NULL REFERENCES logistics.service_requests(id),
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 role text NOT NULL CHECK(role IN ('customer','operator')),
 request_key uuid NOT NULL CHECK(request_key<>'00000000-0000-0000-0000-000000000000'::uuid),
 body text NOT NULL CHECK(logistics.valid_service_text(body,1000)),
 sent_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(request_id,actor_id,role,request_key)
);
CREATE INDEX service_correspondence_page ON logistics.service_correspondence_messages(request_id,id DESC);
CREATE INDEX service_correspondence_actor_time ON logistics.service_correspondence_messages(actor_id,sent_at);
REVOKE ALL ON logistics.service_correspondence_messages FROM PUBLIC,scope_runtime;
REVOKE ALL ON SEQUENCE logistics.service_correspondence_messages_id_seq FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION logistics.service_correspondence_json(m logistics.service_correspondence_messages)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('id',m.id,'serviceRequestId',m.request_id,'role',m.role,'body',m.body,'sentAt',m.sent_at);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION logistics.service_correspondence(subject uuid,target bigint,operator_view boolean,before_id bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; r logistics.service_requests; result jsonb;
BEGIN
 IF operator_view IS NULL OR (before_id IS NOT NULL AND before_id NOT BETWEEN 1 AND 9007199254740991)
 THEN RAISE EXCEPTION 'invalid correspondence parameters' USING ERRCODE='22023'; END IF;
 IF operator_view THEN actor:=logistics.service_operator(subject);
 ELSE SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE; END IF;
 IF actor IS NULL THEN RETURN NULL; END IF;
 SELECT * INTO r FROM logistics.service_requests WHERE id=target
  AND (operator_view OR customer_person_id=actor) FOR SHARE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 WITH page AS MATERIALIZED (
  SELECT * FROM logistics.service_correspondence_messages WHERE request_id=target
   AND (before_id IS NULL OR id<before_id) ORDER BY id DESC LIMIT 51
 )
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(logistics.service_correspondence_json(p::logistics.service_correspondence_messages) ORDER BY p.id DESC)
  FROM (SELECT * FROM page ORDER BY id DESC LIMIT 50) p),'[]'::jsonb),
  'more',(SELECT count(*)>50 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION logistics.send_service_correspondence(subject uuid,target bigint,operator_view boolean,request_key uuid,body text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; r logistics.service_requests; m logistics.service_correspondence_messages; role_name text;
BEGIN
 IF operator_view IS NULL OR request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
  OR NOT logistics.valid_service_text(body,1000)
 THEN RAISE EXCEPTION 'invalid correspondence' USING ERRCODE='22023'; END IF;
 IF operator_view THEN actor:=logistics.service_operator(subject);
 ELSE SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE; END IF;
 IF actor IS NULL THEN RETURN NULL; END IF;
 -- Limit new sends per actor across requests and roles. Replays do not
 -- consume quota. Lock before the request to serialize cross-request sends.
 PERFORM pg_advisory_xact_lock(81095,hashtext(actor::text));
 -- Serialize writes with one another and with request state transitions.
 SELECT * INTO r FROM logistics.service_requests WHERE id=target
  AND (operator_view OR customer_person_id=actor) FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 role_name:=CASE WHEN operator_view THEN 'operator' ELSE 'customer' END;
 SELECT * INTO m FROM logistics.service_correspondence_messages s WHERE s.request_id=target
  AND s.actor_id=actor AND s.role=role_name AND s.request_key=send_service_correspondence.request_key;
 IF FOUND THEN
  IF m.body<>body THEN RAISE EXCEPTION 'correspondence key conflict' USING ERRCODE='P0409'; END IF;
 ELSE
  IF r.status NOT IN ('requested','quoted','accepted','in_progress')
  THEN RAISE EXCEPTION 'request correspondence closed' USING ERRCODE='P0409'; END IF;
  IF (SELECT count(*) FROM logistics.service_correspondence_messages
      WHERE actor_id=actor AND sent_at>clock_timestamp()-interval '1 hour')>=120 THEN
   RAISE EXCEPTION 'correspondence send rate exceeded' USING ERRCODE='P0429';
  END IF;
  INSERT INTO logistics.service_correspondence_messages(request_id,actor_id,role,request_key,body)
   VALUES(target,actor,role_name,request_key,body) RETURNING * INTO m;
 END IF;
 RETURN logistics.service_correspondence_json(m);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION logistics.service_correspondence_json(logistics.service_correspondence_messages),
 logistics.service_correspondence(uuid,bigint,boolean,bigint),
 logistics.send_service_correspondence(uuid,bigint,boolean,uuid,text) FROM PUBLIC,scope_runtime;
GRANT EXECUTE ON FUNCTION logistics.service_correspondence(uuid,bigint,boolean,bigint),
 logistics.send_service_correspondence(uuid,bigint,boolean,uuid,text) TO scope_runtime;
