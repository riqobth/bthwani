-- +goose Up
ALTER TABLE support.cases
 ALTER COLUMN customer_id DROP NOT NULL,
 ADD COLUMN captain_person_id bigint REFERENCES identity.people(id),
 ADD CONSTRAINT cases_reporter_check CHECK (
  (customer_id IS NOT NULL AND captain_person_id IS NULL) OR
  (customer_id IS NULL AND captain_person_id IS NOT NULL AND ride_id IS NOT NULL)),
 ADD CONSTRAINT cases_captain_request_key UNIQUE(captain_person_id,request_id);
ALTER TABLE support.messages DROP CONSTRAINT messages_role_check,
 ADD CONSTRAINT messages_role_check CHECK (role IN ('customer','captain','operator'));

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION support.preserve_case_reference() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF (NEW.order_id,NEW.ride_id,NEW.customer_id,NEW.captain_person_id,NEW.request_id,NEW.subject,NEW.warranty_item_id,
  NEW.warranty_policy_revision,NEW.reported_offer_id,NEW.report_snapshot) IS DISTINCT FROM
  (OLD.order_id,OLD.ride_id,OLD.customer_id,OLD.captain_person_id,OLD.request_id,OLD.subject,OLD.warranty_item_id,
  OLD.warranty_policy_revision,OLD.reported_offer_id,OLD.report_snapshot) THEN
  RAISE EXCEPTION 'case reference is immutable' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.preserve_case_reference() FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION support.case_json(c support.cases) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('id',c.id,'orderId',c.order_id,'subject',c.subject,'state',c.state,
  'createdAt',c.created_at,'resolution',c.resolution,
  'latestMessageId',(SELECT max(m.id) FROM support.messages m WHERE m.case_id=c.id))
  || CASE WHEN c.warranty_item_id IS NULL THEN '{}'::jsonb ELSE
   jsonb_build_object('warrantyItemId',c.warranty_item_id,'warrantyPolicyRevision',coalesce(c.warranty_policy_revision,0)) END
  || CASE WHEN c.report_snapshot IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('productReport',c.report_snapshot) END
  || CASE WHEN c.ride_id IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('rideId',c.ride_id) END
  || CASE WHEN c.captain_person_id IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('reporterRole','captain') END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.case_json(c support.cases) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION support.notify_reply() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF NEW.role='operator' THEN
  INSERT INTO support.notifications(case_id,customer_id,kind,message_id)
  SELECT id,customer_id,'reply',NEW.id FROM support.cases WHERE id=NEW.case_id AND customer_id IS NOT NULL;
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.notify_reply() FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION support.notify_resolution() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF OLD.state='open' AND NEW.state='resolved' AND NEW.customer_id IS NOT NULL THEN
  INSERT INTO support.notifications(case_id,customer_id,kind) VALUES(NEW.id,NEW.customer_id,'resolved');
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.notify_resolution() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION support.captain_actor(subject uuid) RETURNS bigint
 LANGUAGE sql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT c.person_id FROM identity.identity_links l JOIN fulfillment.captains c ON c.person_id=l.person_id
 WHERE l.provider_subject=subject FOR SHARE OF l,c;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.captain_actor(subject uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION support.create_captain_ride_case(subject uuid,ride bigint,key uuid,title text,message text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; c support.cases; first_body text;
BEGIN
 actor:=support.captain_actor(subject);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF ride IS NULL OR ride NOT BETWEEN 1 AND 9007199254740991 OR key IS NULL
  OR key='00000000-0000-0000-0000-000000000000'::uuid OR title IS NULL OR message IS NULL
  OR char_length(title) NOT BETWEEN 1 AND 120 OR title<>btrim(title) OR title ~ '[[:cntrl:]]'
  OR char_length(message) NOT BETWEEN 1 AND 1000 OR message<>btrim(message) OR message ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('bthwani.captain-support-case:'||actor::text||':'||key::text,0));
 SELECT * INTO c FROM support.cases WHERE captain_person_id=actor AND request_id=key;
 IF FOUND THEN
  SELECT body INTO first_body FROM support.messages WHERE case_id=c.id AND actor_id=actor AND role='captain' AND request_id=key;
  IF c.ride_id IS DISTINCT FROM ride OR c.subject<>title OR first_body IS DISTINCT FROM message THEN RETURN '409'::jsonb; END IF;
  RETURN support.case_json(c);
 END IF;
 PERFORM 1 FROM mobility.rides WHERE id=ride AND captain_person_id=actor
  AND status IN ('assigned','arrived','in_progress') FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 INSERT INTO support.cases(ride_id,captain_person_id,request_id,subject) VALUES(ride,actor,key,title) RETURNING * INTO c;
 INSERT INTO support.messages(case_id,actor_id,role,request_id,body) VALUES(c.id,actor,'captain',key,message);
 RETURN support.case_json(c);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.create_captain_ride_case(subject uuid,ride bigint,key uuid,title text,message text) FROM PUBLIC;
GRANT ALL ON FUNCTION support.create_captain_ride_case(subject uuid,ride bigint,key uuid,title text,message text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.captain_ride_cases(subject uuid,ride bigint,before_id bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; result jsonb;
BEGIN
 actor:=support.captain_actor(subject);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF ride IS NOT NULL AND ride NOT BETWEEN 1 AND 9007199254740991 THEN RETURN '400'::jsonb; END IF;
 WITH activity AS (
  SELECT m.case_id,max(m.id) latest FROM support.messages m JOIN support.cases c ON c.id=m.case_id
  WHERE c.captain_person_id=actor AND (ride IS NULL OR c.ride_id=ride) GROUP BY m.case_id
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
REVOKE ALL ON FUNCTION support.captain_ride_cases(subject uuid,ride bigint,before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION support.captain_ride_cases(subject uuid,ride bigint,before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.read_captain_ride_case(subject uuid,target bigint,before_id bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; c support.cases; result jsonb;
BEGIN
 actor:=support.captain_actor(subject);
 SELECT * INTO c FROM support.cases WHERE id=target AND captain_person_id=actor AND actor IS NOT NULL FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 WITH page AS MATERIALIZED (SELECT * FROM support.messages WHERE case_id=target AND (before_id IS NULL OR id<before_id) ORDER BY id DESC LIMIT 51)
 SELECT jsonb_build_object('case',support.case_json(c),'items',coalesce((SELECT jsonb_agg(jsonb_build_object(
  'id',p.id,'role',p.role,'body',p.body,'createdAt',p.created_at) ORDER BY p.id DESC)
  FROM (SELECT * FROM page ORDER BY id DESC LIMIT 50) p),'[]'::jsonb),'more',(SELECT count(*)>50 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.read_captain_ride_case(subject uuid,target bigint,before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION support.read_captain_ride_case(subject uuid,target bigint,before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.reply_captain_ride_case(subject uuid,target bigint,key uuid,message text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; c support.cases; m support.messages;
BEGIN
 actor:=support.captain_actor(subject);
 SELECT * INTO c FROM support.cases WHERE id=target AND captain_person_id=actor AND actor IS NOT NULL FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF key IS NULL OR key='00000000-0000-0000-0000-000000000000'::uuid OR message IS NULL
  OR char_length(message) NOT BETWEEN 1 AND 1000 OR message<>btrim(message) OR message ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO m FROM support.messages WHERE case_id=target AND actor_id=actor AND role='captain' AND request_id=key;
 IF FOUND THEN
  IF m.body<>message THEN RETURN '409'::jsonb; END IF;
 ELSE
  IF c.state<>'open' THEN RETURN '409'::jsonb; END IF;
  INSERT INTO support.messages(case_id,actor_id,role,request_id,body) VALUES(target,actor,'captain',key,message) RETURNING * INTO m;
 END IF;
 RETURN jsonb_build_object('id',m.id,'role',m.role,'body',m.body,'createdAt',m.created_at);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.reply_captain_ride_case(subject uuid,target bigint,key uuid,message text) FROM PUBLIC;
GRANT ALL ON FUNCTION support.reply_captain_ride_case(subject uuid,target bigint,key uuid,message text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.captain_ride_case_by_request(subject uuid,key uuid) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; c support.cases;
BEGIN
 actor:=support.captain_actor(subject);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF key IS NULL OR key='00000000-0000-0000-0000-000000000000'::uuid THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO c FROM support.cases WHERE captain_person_id=actor AND request_id=key;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 RETURN support.case_json(c);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.captain_ride_case_by_request(subject uuid,key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION support.captain_ride_case_by_request(subject uuid,key uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION support.captain_ride_reply_by_request(subject uuid,target bigint,key uuid) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; m support.messages;
BEGIN
 actor:=support.captain_actor(subject);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF key IS NULL OR key='00000000-0000-0000-0000-000000000000'::uuid THEN RETURN '400'::jsonb; END IF;
 SELECT m1.* INTO m FROM support.messages m1 JOIN support.cases c ON c.id=m1.case_id
  WHERE c.id=target AND c.captain_person_id=actor AND m1.actor_id=actor AND m1.role='captain' AND m1.request_id=key;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 RETURN jsonb_build_object('id',m.id,'role',m.role,'body',m.body,'createdAt',m.created_at);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.captain_ride_reply_by_request(subject uuid,target bigint,key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION support.captain_ride_reply_by_request(subject uuid,target bigint,key uuid) TO scope_runtime;
