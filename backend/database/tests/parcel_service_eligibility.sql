\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (98601),(98602),(98603);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('98601000-0000-4000-8000-000000000001',98601),
 ('98602000-0000-4000-8000-000000000001',98602),
 ('98603000-0000-4000-8000-000000000001',98603);
INSERT INTO operators.operators(id,person_id,state) VALUES (98601,98601,'active');
INSERT INTO fulfillment.captains(person_id,active,available_until) VALUES (98603,true,now()+interval '1 hour');
DO $$
DECLARE
 op uuid:='98601000-0000-4000-8000-000000000001';
 cust uuid:='98602000-0000-4000-8000-000000000001';
 cap uuid:='98603000-0000-4000-8000-000000000001';
 city bigint; area bigint; target bigint; p jsonb; hold jsonb;
BEGIN
 city:=geography.create_city(op,'YE','Eligibility city');
 area:=geography.create_service_area(op,city,'Eligibility area');
 PERFORM fulfillment.upsert_captain_vehicle(cap,'car','EL-500','Toyota','White',0);
 p:=logistics.create_parcel_request(cust,area,'Pickup',area,'Dropoff','Recipient','Parcel',gen_random_uuid());
 target:=(p->>'id')::bigint;
 ASSERT geography.update_service_area(op,area,1,'Eligibility area',false)=2;
 BEGIN
  PERFORM logistics.operator_update_parcel_expiry(target,1,'quoted',100,'YER','',NULL);
  ASSERT false,'inactive area quoted';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 p:=logistics.operator_update_parcel_expiry(target,1,'cancelled',NULL,NULL,'Area closed',NULL);
 ASSERT p->>'status'='cancelled' AND (p->>'revision')::bigint=2;
 ASSERT geography.update_service_area(op,area,2,'Eligibility area',true)=3;
 p:=logistics.create_parcel_request(cust,area,'Pickup',area,'Dropoff','Recipient','Parcel',gen_random_uuid());
 target:=(p->>'id')::bigint;
 ASSERT geography.update_city(op,city,1,'YE','Eligibility city',false)=2;
 BEGIN
  PERFORM logistics.operator_update_parcel_expiry(target,1,'quoted',100,'YER','',NULL);
  ASSERT false,'inactive city quoted';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 ASSERT geography.update_city(op,city,2,'YE','Eligibility city',true)=3;
 p:=logistics.operator_update_parcel_expiry(target,1,'quoted',100,'YER','',NULL);
 ASSERT geography.update_service_area(op,area,3,'Eligibility area',false)=4;
 BEGIN
  PERFORM logistics.approve_customer_parcel_quote(cust,target,2);
  ASSERT false,'inactive area approved';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 ASSERT geography.update_service_area(op,area,4,'Eligibility area',true)=5;
 p:=logistics.approve_customer_parcel_quote(cust,target,2);
 ASSERT geography.update_city(op,city,3,'YE','Eligibility city',false)=4;
 ASSERT logistics.approve_customer_parcel_quote(cust,target,2)=p;
 ASSERT NOT EXISTS(SELECT FROM jsonb_array_elements(logistics.captain_list_parcels(cap)) x WHERE (x->>'id')::bigint=target);
 BEGIN
  PERFORM logistics.captain_transition_parcel(cap,target,3,'accept');
  ASSERT false,'inactive city assigned';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 ASSERT geography.update_city(op,city,4,'YE','Eligibility city',true)=5;
 ASSERT EXISTS(SELECT FROM jsonb_array_elements(logistics.captain_list_parcels(cap)) x WHERE (x->>'id')::bigint=target);
 hold:=fulfillment.place_vehicle_safety_hold(op,'98600000-0000-4000-8000-000000000050',98603,1,'Damage','Repair');
 ASSERT NOT EXISTS(SELECT FROM jsonb_array_elements(logistics.captain_list_parcels(cap)) x WHERE (x->>'id')::bigint=target);
 BEGIN
  PERFORM logistics.captain_transition_parcel(cap,target,3,'accept');
  ASSERT false,'safety-held vehicle assigned';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 PERFORM fulfillment.release_vehicle_safety_hold(op,'98600000-0000-4000-8000-000000000060',(hold->>'id')::bigint,1,'Repaired');
 p:=logistics.captain_transition_parcel(cap,target,3,'accept');
 ASSERT p->>'status'='accepted';
 ASSERT geography.update_service_area(op,area,5,'Eligibility area',false)=6;
 ASSERT EXISTS(SELECT FROM jsonb_array_elements(logistics.captain_list_parcels(cap)) x WHERE (x->>'id')::bigint=target);
 p:=logistics.captain_transition_parcel(cap,target,4,'pickup');
 ASSERT p->>'status'='in_transit';
END;
$$;
ROLLBACK;
