\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (96101),(96102),(96103);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('96101000-0000-4000-8000-000000000001',96101),
 ('96102000-0000-4000-8000-000000000001',96102),
 ('96103000-0000-4000-8000-000000000001',96103);
INSERT INTO fulfillment.captains(person_id,active,available_until)
 VALUES (96102,true,now()+interval '1 hour'),(96103,true,now()+interval '1 hour');
DO $$
DECLARE
 customer uuid:='96101000-0000-4000-8000-000000000001';
 captain uuid:='96102000-0000-4000-8000-000000000001';
 other uuid:='96103000-0000-4000-8000-000000000001';
 p jsonb; pid bigint; action text;
BEGIN
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 p:=logistics.create_parcel_request(customer,1,'منزل',2,'مكتب','مستلم','مستندات',gen_random_uuid());
 pid:=(p->>'id')::bigint;
 ASSERT NOT EXISTS (SELECT FROM jsonb_array_elements(logistics.captain_list_parcels(captain)) r WHERE (r->>'id')::bigint=pid);
 BEGIN
  PERFORM logistics.captain_transition_parcel(captain,pid,1,'accept');
  ASSERT false,'unquoted parcel cannot be assigned';
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 FOREACH action IN ARRAY ARRAY['accepted','in_transit','delivered'] LOOP
  BEGIN
   PERFORM logistics.operator_update_parcel(pid,1,action,NULL,NULL,'');
   ASSERT false,'operator cannot perform custody transitions';
  EXCEPTION WHEN invalid_parameter_value THEN NULL;
  END;
 END LOOP;
 p:=logistics.operator_update_parcel(pid,1,'quoted',1500,'YER','عرض');
 ASSERT p->>'status'='quoted' AND (p->>'revision')::bigint=2;
 BEGIN
  PERFORM logistics.operator_update_parcel(pid,2,'cancelled',1,'YER','');
  ASSERT false,'cancellation cannot change quote';
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 p:=logistics.captain_transition_parcel(captain,pid,2,'accept');
 ASSERT p->>'status'='accepted' AND (p->>'captainPersonId')::bigint=96102;
 BEGIN
  PERFORM logistics.operator_update_parcel(pid,3,'quoted',100,'YER','');
  ASSERT false,'assigned quote cannot be changed';
 EXCEPTION WHEN serialization_failure THEN NULL;
 END;
 BEGIN
  PERFORM logistics.operator_update_parcel(pid,3,'cancelled',NULL,NULL,'');
  ASSERT false,'assigned parcel cannot be cancelled by operator';
 EXCEPTION WHEN serialization_failure THEN NULL;
 END;
 BEGIN
  PERFORM logistics.captain_transition_parcel(other,pid,3,'pickup');
  ASSERT false,'foreign Captain cannot take custody';
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 p:=logistics.captain_transition_parcel(captain,pid,3,'pickup');
 ASSERT p->>'status'='in_transit';
 p:=logistics.captain_transition_parcel(captain,pid,4,'deliver');
 ASSERT p->>'status'='delivered' AND (p->>'quoteMinor')::bigint=1500 AND p->>'quoteCurrency'='YER';
 BEGIN
  PERFORM logistics.operator_update_parcel(pid,5,'cancelled',NULL,NULL,'');
  ASSERT false,'delivered parcel is immutable';
 EXCEPTION WHEN serialization_failure THEN NULL;
 END;
 p:=logistics.create_parcel_request(customer,1,'منزل',2,'مكتب','مستلم','طرد آخر',gen_random_uuid());
 pid:=(p->>'id')::bigint;
 p:=logistics.operator_update_parcel(pid,1,'quoted',2000,'YER','');
 p:=logistics.operator_update_parcel(pid,2,'cancelled',NULL,NULL,'');
 ASSERT p->>'status'='cancelled' AND (p->>'quoteMinor')::bigint=2000;
END;
$$;
ROLLBACK;
