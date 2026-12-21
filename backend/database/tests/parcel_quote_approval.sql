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
DECLARE customer uuid:='97001000-0000-4000-8000-000000000001';
 captain uuid:='97002000-0000-4000-8000-000000000001';
 other uuid:='97003000-0000-4000-8000-000000000001';
 p jsonb; approved jsonb; id bigint; city bigint; area bigint;
BEGIN
 city:=geography.create_city(other,'YE','مدينة الموافقة');
 area:=geography.create_service_area(other,city,'منطقة الموافقة');
 p:=logistics.create_parcel_request(customer,area,'منزل',area,'مكتب','مستلم','طرد',gen_random_uuid());
 id:=(p->>'id')::bigint;
 p:=logistics.operator_update_parcel(id,1,'quoted',1500,'YER','');
 ASSERT NOT (p->>'quoteApproved')::boolean;
 ASSERT logistics.captain_list_parcels(captain)='[]'::jsonb;
 ASSERT logistics.approve_customer_parcel_quote(other,id,2) IS NULL;
 BEGIN
  PERFORM logistics.captain_transition_parcel(captain,id,2,'accept');
  ASSERT false,'unapproved quote cannot be assigned';
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 approved:=logistics.approve_customer_parcel_quote(customer,id,2);
 ASSERT (approved->>'quoteApproved')::boolean AND (approved->>'revision')::bigint=3;
 ASSERT logistics.approve_customer_parcel_quote(customer,id,2)=approved;
 ASSERT jsonb_array_length(logistics.captain_list_parcels(captain))=1;
 p:=logistics.operator_update_parcel(id,3,'quoted',1700,'YER','');
 ASSERT NOT (p->>'quoteApproved')::boolean AND logistics.captain_list_parcels(captain)='[]'::jsonb;
 BEGIN
  PERFORM logistics.approve_customer_parcel_quote(customer,id,2);
  ASSERT false,'old approval cannot approve a changed quote';
 EXCEPTION WHEN serialization_failure THEN NULL;
 END;
 approved:=logistics.approve_customer_parcel_quote(customer,id,4);
 ASSERT (approved->>'revision')::bigint=5 AND (approved->>'quoteMinor')::bigint=1700;
 p:=logistics.captain_transition_parcel(captain,id,5,'accept');
 ASSERT p->>'status'='accepted' AND (p->>'quoteApproved')::boolean;
 ASSERT logistics.approve_customer_parcel_quote(customer,id,4)=p;
END $$;
SET LOCAL ROLE scope_runtime;
DO $$ BEGIN
 ASSERT has_function_privilege('scope_runtime','logistics.approve_customer_parcel_quote(uuid,bigint,bigint)','EXECUTE');
 ASSERT NOT has_table_privilege('scope_runtime','logistics.parcel_requests','UPDATE');
END $$;
ROLLBACK;
