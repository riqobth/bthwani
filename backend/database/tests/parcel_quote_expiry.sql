\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (97001),(97002),(97003);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('97001000-0000-4000-8000-000000000001',97001),
 ('97002000-0000-4000-8000-000000000001',97002),
 ('97003000-0000-4000-8000-000000000001',97003);
INSERT INTO operators.operators(id,person_id,state) VALUES (97003,97003,'active');
INSERT INTO fulfillment.captains(person_id,active,available_until) VALUES (97002,true,now()+interval '1 hour');
DO $$
#variable_conflict use_variable
DECLARE customer uuid:='97001000-0000-4000-8000-000000000001';
 captain uuid:='97002000-0000-4000-8000-000000000001';
 other uuid:='97003000-0000-4000-8000-000000000001';
 p jsonb; id bigint; city bigint; area bigint; deadline timestamptz:=clock_timestamp()+interval '30 minutes';
BEGIN
 city:=geography.create_city(other,'YE','مدينة الانتهاء');
 area:=geography.create_service_area(other,city,'منطقة الانتهاء');
 p:=logistics.create_parcel_request(customer,area,'منزل',area,'مكتب','مستلم','طرد',gen_random_uuid());
 id:=(p->>'id')::bigint;
 BEGIN
  PERFORM logistics.operator_update_parcel_expiry(id,1,'quoted',100,'YER','',clock_timestamp()-interval '1 minute');
  ASSERT false,'past deadline rejected';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 p:=logistics.operator_update_parcel_expiry(id,1,'quoted',100,'YER','',deadline);
 ASSERT p->>'quoteExpiresAt' IS NOT NULL;
 -- Simulate the passage of the quote deadline in the disposable fixture.
 UPDATE logistics.parcel_requests SET quote_expires_at=clock_timestamp()-interval '1 second' WHERE parcel_requests.id=id;
 BEGIN
  PERFORM logistics.approve_customer_parcel_quote(customer,id,2);
  ASSERT false,'expired quote cannot be approved';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 p:=logistics.operator_update_parcel_expiry(id,2,'quoted',120,'YER','',deadline);
 ASSERT NOT (p->>'quoteApproved')::boolean;
 p:=logistics.approve_customer_parcel_quote(customer,id,3);
 ASSERT (p->>'quoteApproved')::boolean AND jsonb_array_length(logistics.captain_list_parcels(captain))=1;
 UPDATE logistics.parcel_requests SET quote_expires_at=clock_timestamp()-interval '1 second' WHERE parcel_requests.id=id;
 ASSERT logistics.captain_list_parcels(captain)='[]'::jsonb;
 BEGIN
  PERFORM logistics.captain_transition_parcel(captain,id,4,'accept');
  ASSERT false,'expired quote cannot be assigned';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 p:=logistics.operator_update_parcel_expiry(id,4,'quoted',130,'YER','',NULL);
 ASSERT p->'quoteExpiresAt'='null'::jsonb AND NOT (p->>'quoteApproved')::boolean;
 ASSERT logistics.approve_customer_parcel_quote(customer,id,5)->>'quoteApproved'='true';
END $$;
ROLLBACK;
