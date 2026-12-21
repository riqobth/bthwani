-- Seed an in-transit parcel under v191 for the forward migration verifier.
\set ON_ERROR_STOP on
BEGIN;
INSERT INTO identity.people(id) VALUES (97201),(97202),(97203);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('97201000-0000-4000-8000-000000000001',97201),
 ('97202000-0000-4000-8000-000000000001',97202),
 ('97203000-0000-4000-8000-000000000001',97203);
INSERT INTO operators.operators(id,person_id,state) VALUES (97203,97203,'active');
INSERT INTO fulfillment.captains(person_id,active,available_until) VALUES (97202,true,now()+interval '1 hour');
DO $$
DECLARE
 customer uuid:='97201000-0000-4000-8000-000000000001';
 captain uuid:='97202000-0000-4000-8000-000000000001';
 operator uuid:='97203000-0000-4000-8000-000000000001';
 city bigint; area bigint; p jsonb; parcel_id bigint;
BEGIN
 city:=geography.create_city(operator,'YE','مدينة ترقية الطرد');
 area:=geography.create_service_area(operator,city,'منطقة ترقية الطرد');
 p:=logistics.create_parcel_request(customer,area,'منزل',area,'مكتب','مستلم','طرد ترقية',gen_random_uuid());
 parcel_id:=(p->>'id')::bigint;
 p:=logistics.operator_update_parcel_expiry(parcel_id,1,'quoted',100,'YER','',NULL);
 p:=logistics.approve_customer_parcel_quote(customer,parcel_id,2);
 p:=logistics.captain_transition_parcel(captain,parcel_id,3,'accept');
 p:=logistics.captain_transition_parcel(captain,parcel_id,4,'pickup');
END;
$$;
COMMIT;
