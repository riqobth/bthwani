-- Verify the authoritative ride rating and ownership in an isolated database.
BEGIN;
DO $$
DECLARE
 captain uuid:='00000000-0000-4000-8000-000000919002';
 other uuid:='00000000-0000-4000-8000-000000919003';
 result jsonb; replay jsonb;
BEGIN
 INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE VALUES(919001),(919002),(919003);
 INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
  ('00000000-0000-4000-8000-000000919001',919001),(captain,919002),(other,919003);
 INSERT INTO fulfillment.captains(person_id,active,availability_revision,service) VALUES(919002,true,1,'passenger'),(919003,true,1,'passenger');
 PERFORM set_config('session_replication_role','replica',true);
 INSERT INTO mobility.rides(id,customer_person_id,captain_person_id,pickup_area_id,pickup_address,dropoff_area_id,
  dropoff_address,vehicle_class,status,request_id,rating) OVERRIDING SYSTEM VALUE
 VALUES(919011,919001,919002,916011,'A',916011,'B','economy','completed',
  '00000000-0000-4000-8000-000000919011',4);
 PERFORM set_config('session_replication_role','origin',true);
 result:=support.submit_captain_appeal(other,'10000000-0000-4000-8000-000000919001',
  'rating','ride-rating:919011','تقييم الرحلة #919011: 4/5','سبب الاعتراض');
 IF result<>'404'::jsonb THEN RAISE EXCEPTION 'foreign rating exposed: %',result; END IF;
 result:=support.submit_captain_appeal(captain,'10000000-0000-4000-8000-000000919001',
  'rating','ride-rating:919011','تقييم الرحلة #919011: 1/5','سبب الاعتراض');
 IF result<>'409'::jsonb THEN RAISE EXCEPTION 'forged rating accepted: %',result; END IF;
 result:=support.submit_captain_appeal(captain,'10000000-0000-4000-8000-000000919001',
  'rating','ride-rating:919011','تقييم الرحلة #919011: 4/5','سبب الاعتراض');
 replay:=support.submit_captain_appeal(captain,'10000000-0000-4000-8000-000000919001',
  'rating','ride-rating:919011','تقييم الرحلة #919011: 4/5','سبب الاعتراض');
 IF result->>'id' IS NULL OR result<>replay OR result->>'originalDecision'<>'تقييم الرحلة #919011: 4/5' THEN
  RAISE EXCEPTION 'rating appeal or replay failed: %, %',result,replay;
 END IF;
 IF support.submit_captain_appeal(captain,'10000000-0000-4000-8000-000000919002',
  'rating','ride-rating:919011','تقييم الرحلة #919011: 4/5','سبب آخر')<>'409'::jsonb THEN
  RAISE EXCEPTION 'duplicate active appeal accepted';
 END IF;
END $$;
ROLLBACK;
