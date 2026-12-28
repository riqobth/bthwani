BEGIN;
INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE VALUES (917001),(917002);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('00000000-0000-4000-8000-000000917001',917001),('00000000-0000-4000-8000-000000917002',917002);
INSERT INTO operators.operators(id,person_id,state) OVERRIDING SYSTEM VALUE VALUES (917001,917001,'active');
INSERT INTO fulfillment.captains(person_id,active,available_until,availability_revision)
 VALUES (917002,true,clock_timestamp()+interval '1 hour',1);
DO $test$
DECLARE shift jsonb; ride bigint;
BEGIN
 SELECT id INTO STRICT ride FROM mobility.rides WHERE request_id='00000000-0000-4000-8000-000000916003';
 IF NOT fulfillment.captain_shift_allows_assignment(917002) THEN RAISE EXCEPTION 'manual availability rejected'; END IF;
 shift:=fulfillment.schedule_captain_shift('00000000-0000-4000-8000-000000917001',917002,
  clock_timestamp()+interval '1 hour',clock_timestamp()+interval '2 hours',NULL);
 IF shift->>'state'<>'scheduled' OR fulfillment.captain_shift_allows_assignment(917002)
  OR (SELECT available_until FROM fulfillment.captains WHERE person_id=917002) IS NOT NULL
 THEN RAISE EXCEPTION 'schedule failed to clear manual availability'; END IF;
 BEGIN
  UPDATE mobility.rides SET captain_person_id=917002,status='assigned' WHERE id=ride;
  RAISE EXCEPTION 'ride assigned outside shift';
 EXCEPTION WHEN serialization_failure THEN NULL;
 END;
 IF fulfillment.transition_captain_shift('00000000-0000-4000-8000-000000917002',(shift->>'id')::bigint,1,'start') <> '409'::jsonb THEN
  RAISE EXCEPTION 'future shift started'; END IF;
END;
$test$;
ROLLBACK;
