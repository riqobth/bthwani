BEGIN;
INSERT INTO identity.people(id) OVERRIDING SYSTEM VALUE VALUES (930010);
INSERT INTO operators.operators(id,person_id,state) OVERRIDING SYSTEM VALUE VALUES (930010,930010,'active');
INSERT INTO fulfillment.captains(person_id,active,availability_revision,service) VALUES (930010,true,1,'passenger');
SET LOCAL session_replication_role=replica;
UPDATE mobility.rides SET status='in_progress',captain_person_id=930010
 WHERE request_id='00000000-0000-4000-8000-000000916003';
SET LOCAL session_replication_role=origin;
SELECT set_config('bthwani.tracking_ride',id::text,true),
 set_config('bthwani.tracking_revision',revision::text,true),
 set_config('bthwani.tracking_pickup',pickup_address,true),
 set_config('bthwani.tracking_dropoff',dropoff_address,true),
 set_config('bthwani.tracking_intermediate',intermediate_address,true)
 FROM mobility.rides WHERE request_id='00000000-0000-4000-8000-000000916003';
SET LOCAL ROLE scope_runtime;
DO $test$
DECLARE
 owner uuid:='00000000-0000-4000-8000-000000916002';
 other uuid:='00000000-0000-4000-8000-000000902001';
 ride bigint:=current_setting('bthwani.tracking_ride')::bigint;
 rev bigint:=current_setting('bthwani.tracking_revision')::bigint;
 pickup text:=current_setting('bthwani.tracking_pickup');
 dropoff text:=current_setting('bthwani.tracking_dropoff');
 intermediate text:=current_setting('bthwani.tracking_intermediate',true);
 h1 text:=repeat('a',64);h2 text:=repeat('b',64);h3 text:=repeat('c',64);
 result jsonb; public jsonb;
BEGIN
 IF mobility.read_ride_tracking(other,ride)<>'404'::jsonb OR
  mobility.change_ride_tracking_route(other,ride,0,h1,rev,pickup,dropoff,intermediate)<>'404'::jsonb OR
  mobility.read_ride_tracking(owner,ride)->>'version'<>'0' OR
  mobility.change_ride_tracking_route(owner,ride,0,h1,rev+1,pickup,dropoff,intermediate)<>'409'::jsonb OR
  mobility.change_ride_tracking_route(owner,ride,0,h1,rev,'Changed',dropoff,intermediate)<>'409'::jsonb
 THEN RAISE EXCEPTION 'Tracking consent or ownership bypass'; END IF;
 result:=mobility.change_ride_tracking_route(owner,ride,0,h1,rev,pickup,dropoff,intermediate);
 IF result->>'active'<>'true' OR result->>'version'<>'1' OR
  mobility.change_ride_tracking_route(owner,ride,0,h1,rev,pickup,dropoff,intermediate)<>result OR
  mobility.change_ride_tracking_route(owner,ride,0,h2,rev,pickup,dropoff,intermediate)<>'409'::jsonb
 THEN RAISE EXCEPTION 'Tracking replay or conflict failed'; END IF;
 public:=mobility.public_ride_tracking(h1);
 IF public->>'status'<>'in_progress' OR public->>'pickupAddress'<>pickup OR
  public->>'dropoffAddress'<>dropoff OR public->>'intermediateAddress' IS DISTINCT FROM current_setting('bthwani.tracking_intermediate') OR (SELECT count(*) FROM jsonb_object_keys(public))<>5 OR
  mobility.public_ride_tracking(h2)<>'404'::jsonb
 THEN RAISE EXCEPTION 'Invalid public tracking projection'; END IF;
 result:=mobility.change_ride_tracking_route(owner,ride,1,h2,rev,pickup,dropoff,intermediate);
 IF result->>'version'<>'2' OR mobility.public_ride_tracking(h1)<>'404'::jsonb OR
  mobility.public_ride_tracking(h2)->>'status'<>'in_progress'
 THEN RAISE EXCEPTION 'Rotation did not invalidate the old token'; END IF;
 result:=mobility.change_ride_tracking_route(owner,ride,2,NULL,NULL,NULL,NULL,NULL);
 IF result->>'active'<>'false' OR result->>'version'<>'3' OR
  mobility.change_ride_tracking_route(owner,ride,2,NULL,NULL,NULL,NULL,NULL)<>result OR
  mobility.public_ride_tracking(h2)<>'404'::jsonb OR
  mobility.change_ride_tracking_route(owner,ride,3,h1,rev,pickup,dropoff,intermediate)<>'409'::jsonb
 THEN RAISE EXCEPTION 'Revocation or retired-token protection failed'; END IF;
 result:=mobility.change_ride_tracking_route(owner,ride,3,h3,rev,pickup,dropoff,intermediate);
 IF result->>'active'<>'true' THEN RAISE EXCEPTION 'Replacement failed'; END IF;
END;
$test$;
RESET ROLE;
UPDATE mobility.ride_tracking_links SET expires_at=clock_timestamp()-interval '1 second';
SET LOCAL ROLE scope_runtime;
DO $expired$
BEGIN
 IF mobility.public_ride_tracking(repeat('c',64))<>'404'::jsonb OR
  mobility.read_ride_tracking('00000000-0000-4000-8000-000000916002',current_setting('bthwani.tracking_ride')::bigint)->>'active'<>'false'
 THEN RAISE EXCEPTION 'Expired link remained active'; END IF;
END;
$expired$;
RESET ROLE;
UPDATE mobility.ride_tracking_links SET expires_at=clock_timestamp()+interval '1 hour';
DO $immutable$
BEGIN
 BEGIN
  UPDATE mobility.rides SET pickup_address='Changed',revision=revision+1
   WHERE id=current_setting('bthwani.tracking_ride')::bigint;
  RAISE EXCEPTION 'Submitted pickup changed';
 EXCEPTION WHEN serialization_failure THEN NULL;
 END;
 BEGIN
  UPDATE mobility.rides SET intermediate_address='Changed stop',revision=revision+1
   WHERE id=current_setting('bthwani.tracking_ride')::bigint;
  RAISE EXCEPTION 'Submitted stop changed';
 EXCEPTION WHEN serialization_failure THEN NULL;
 END;
END;
$immutable$;
-- Ending and reopening the synthetic ride cannot restore the old link.
UPDATE mobility.rides SET status='cancelled',revision=revision+1
 WHERE id=current_setting('bthwani.tracking_ride')::bigint;
UPDATE mobility.rides SET status='in_progress',revision=revision+1
 WHERE id=current_setting('bthwani.tracking_ride')::bigint;
SET LOCAL ROLE scope_runtime;
DO $changed$
BEGIN
 IF mobility.public_ride_tracking(repeat('c',64))<>'404'::jsonb OR
  mobility.read_ride_tracking('00000000-0000-4000-8000-000000916002',current_setting('bthwani.tracking_ride')::bigint)->>'active'<>'false'
 THEN RAISE EXCEPTION 'Changed route revived a link'; END IF;
END;
$changed$;
RESET ROLE;
SET LOCAL ROLE scope_runtime;
DO $active$
DECLARE
 owner uuid:='00000000-0000-4000-8000-000000916002';
 ride bigint:=current_setting('bthwani.tracking_ride')::bigint;
 rev bigint:=current_setting('bthwani.tracking_revision')::bigint+2;
 version bigint:= (mobility.read_ride_tracking(owner,ride)->>'version')::bigint;
 result jsonb;
BEGIN
 result:=mobility.change_ride_tracking_route(owner,ride,version,repeat('d',64),rev,
  current_setting('bthwani.tracking_pickup'),current_setting('bthwani.tracking_dropoff'),current_setting('bthwani.tracking_intermediate',true));
 IF result->>'active'<>'true' OR mobility.public_ride_tracking(repeat('d',64))->>'status'<>'in_progress'
 THEN RAISE EXCEPTION 'Fresh link was not active before ending the ride'; END IF;
END;
$active$;
RESET ROLE;
UPDATE mobility.rides SET status='cancelled' WHERE id=current_setting('bthwani.tracking_ride')::bigint;
SELECT set_config('bthwani.ended_revision',revision::text,true) FROM mobility.rides
 WHERE id=current_setting('bthwani.tracking_ride')::bigint;
SET LOCAL ROLE scope_runtime;
DO $ended$
DECLARE
 owner uuid:='00000000-0000-4000-8000-000000916002';
 ride bigint:=current_setting('bthwani.tracking_ride')::bigint;
 version bigint:=(mobility.read_ride_tracking(owner,ride)->>'version')::bigint;
BEGIN
 IF mobility.public_ride_tracking(repeat('d',64))<>'404'::jsonb OR
  mobility.change_ride_tracking_route(owner,ride,version,repeat('e',64),
  current_setting('bthwani.ended_revision')::bigint,current_setting('bthwani.tracking_pickup'),
  current_setting('bthwani.tracking_dropoff'),current_setting('bthwani.tracking_intermediate',true))<>'409'::jsonb
 THEN RAISE EXCEPTION 'Ended ride accepted a link'; END IF;
END;
$ended$;
ROLLBACK;
