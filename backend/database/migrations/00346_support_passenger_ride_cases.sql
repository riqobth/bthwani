-- +goose Up
ALTER TABLE support.cases
 ADD COLUMN ride_id bigint REFERENCES mobility.rides(id),
 DROP CONSTRAINT cases_subject_reference_check,
 ADD CONSTRAINT cases_subject_reference_check CHECK (
  (order_id IS NOT NULL AND ride_id IS NULL AND reported_offer_id IS NULL AND report_snapshot IS NULL) OR
  (order_id IS NULL AND ride_id IS NOT NULL AND warranty_item_id IS NULL AND warranty_policy_revision IS NULL
   AND reported_offer_id IS NULL AND report_snapshot IS NULL) OR
  (order_id IS NULL AND ride_id IS NULL AND reported_offer_id IS NOT NULL AND reported_offer_id BETWEEN 1 AND 9007199254740991 AND
   report_snapshot IS NOT NULL AND jsonb_typeof(report_snapshot)='object' AND
   (report_snapshot->>'offerId')::bigint=reported_offer_id AND warranty_item_id IS NULL AND warranty_policy_revision IS NULL)
 );

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION support.case_json(c support.cases) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('id',c.id,'orderId',c.order_id,'subject',c.subject,'state',c.state,
  'createdAt',c.created_at,'resolution',c.resolution,
  'latestMessageId',(SELECT max(m.id) FROM support.messages m WHERE m.case_id=c.id))
  || CASE WHEN c.warranty_item_id IS NULL THEN '{}'::jsonb ELSE
   jsonb_build_object('warrantyItemId',c.warranty_item_id,'warrantyPolicyRevision',coalesce(c.warranty_policy_revision,0)) END
  || CASE WHEN c.report_snapshot IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('productReport',c.report_snapshot) END
  || CASE WHEN c.ride_id IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('rideId',c.ride_id) END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.case_json(c support.cases) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION support.create_ride_case(subject uuid,target_ride bigint,key uuid,title text,message text) RETURNS jsonb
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
 IF NOT EXISTS(SELECT FROM mobility.rides WHERE id=target_ride AND customer_person_id=actor
  AND captain_person_id IS NOT NULL AND status IN ('completed','cancelled'))
 THEN RETURN '404'::jsonb; END IF;
 INSERT INTO support.cases(ride_id,customer_id,request_id,subject) VALUES(target_ride,actor,key,title) RETURNING * INTO c;
 INSERT INTO support.messages(case_id,actor_id,role,request_id,body) VALUES(c.id,actor,'customer',key,message);
 RETURN support.case_json(c);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.create_ride_case(subject uuid,target_ride bigint,key uuid,title text,message text) FROM PUBLIC;
GRANT ALL ON FUNCTION support.create_ride_case(subject uuid,target_ride bigint,key uuid,title text,message text) TO scope_runtime;
