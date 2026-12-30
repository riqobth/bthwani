-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION support.create_ride_case(subject uuid,target_ride bigint,key uuid,title text,message text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; c support.cases%ROWTYPE; first_body text;
BEGIN
 actor:=support.actor(subject,false);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF target_ride IS NULL OR target_ride NOT BETWEEN 1 AND 9007199254740991 OR key IS NULL
  OR key='00000000-0000-0000-0000-000000000000'::uuid OR title IS NULL OR message IS NULL
  OR char_length(title) NOT BETWEEN 1 AND 120 OR title<>btrim(title) OR title ~ '[[:cntrl:]]'
  OR char_length(message) NOT BETWEEN 1 AND 1000 OR message<>btrim(message) OR message ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
 -- All case types share the same request identity and lock.
 PERFORM pg_advisory_xact_lock(hashtextextended('bthwani.support-case:'||actor::text||':'||key::text,0));
 SELECT * INTO c FROM support.cases WHERE customer_id=actor AND request_id=key;
 IF FOUND THEN
  SELECT body INTO first_body FROM support.messages WHERE case_id=c.id AND actor_id=actor AND role='customer' AND request_id=key;
  IF c.ride_id IS DISTINCT FROM target_ride OR c.subject<>title OR first_body IS DISTINCT FROM message
  THEN RETURN '409'::jsonb; END IF;
  RETURN support.case_json(c);
 END IF;
 -- Serialize eligibility with assignment and ride lifecycle changes.
 PERFORM 1 FROM mobility.rides WHERE id=target_ride AND customer_person_id=actor
  AND captain_person_id IS NOT NULL AND status IN ('assigned','arrived','in_progress','completed','cancelled')
  FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 INSERT INTO support.cases(ride_id,customer_id,request_id,subject) VALUES(target_ride,actor,key,title) RETURNING * INTO c;
 INSERT INTO support.messages(case_id,actor_id,role,request_id,body) VALUES(c.id,actor,'customer',key,message);
 RETURN support.case_json(c);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.create_ride_case(subject uuid,target_ride bigint,key uuid,title text,message text) FROM PUBLIC;
GRANT ALL ON FUNCTION support.create_ride_case(subject uuid,target_ride bigint,key uuid,title text,message text) TO scope_runtime;
