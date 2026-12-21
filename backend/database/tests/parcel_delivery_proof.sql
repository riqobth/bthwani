\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (97101),(97102),(97103);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('97101000-0000-4000-8000-000000000001',97101),
 ('97102000-0000-4000-8000-000000000001',97102),
 ('97103000-0000-4000-8000-000000000001',97103);
INSERT INTO operators.operators(id,person_id,state) VALUES (97103,97103,'active');
INSERT INTO fulfillment.captains(person_id,active,available_until) VALUES (97102,true,now()+interval '1 hour');
DO $$
#variable_conflict use_variable
DECLARE
 customer uuid:='97101000-0000-4000-8000-000000000001';
 captain uuid:='97102000-0000-4000-8000-000000000001';
 other uuid:='97103000-0000-4000-8000-000000000001';
 city bigint; area bigint; id bigint; p jsonb; code text;
BEGIN
 city:=geography.create_city(other,'YE','مدينة إثبات');
 area:=geography.create_service_area(other,city,'منطقة إثبات');
 p:=logistics.create_parcel_request(customer,area,'منزل',area,'مكتب','مستلم','طرد',gen_random_uuid());
 id:=(p->>'id')::bigint;
 p:=logistics.operator_update_parcel_expiry(id,1,'quoted',100,'YER','',NULL);
 p:=logistics.approve_customer_parcel_quote(customer,id,2);
 p:=logistics.captain_transition_parcel(captain,id,3,'accept');
 BEGIN
  PERFORM logistics.captain_transition_parcel(captain,id,NULL,'pickup');
  ASSERT false,'missing revision cannot take custody';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 p:=logistics.captain_transition_parcel(captain,id,4,'pickup');
 ASSERT p->>'status'='in_transit' AND NOT p ? 'handoffCode';
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 SELECT item->>'handoffCode' INTO code FROM jsonb_array_elements(logistics.captain_list_parcels(captain)) item
 WHERE (item->>'id')::bigint=id;
 ASSERT code ~ '^[0-9a-f]{8}$';
 ASSERT logistics.confirm_customer_parcel_delivery(other,id,5,code) IS NULL;
 ASSERT NOT (logistics.list_customer_parcels(customer)->0 ? 'handoffCode');
 ASSERT NOT (logistics.operator_list_parcels()->0 ? 'handoffCode');
 BEGIN
  PERFORM logistics.captain_transition_parcel(captain,id,5,'deliver');
  ASSERT false,'Captain cannot confirm delivery';
 EXCEPTION WHEN serialization_failure THEN NULL; END;
 ASSERT logistics.confirm_customer_parcel_delivery(customer,id,5,
   CASE WHEN code='00000000' THEN '11111111' ELSE '00000000' END)->>'proofRejected'='true';
 ASSERT logistics.confirm_customer_parcel_delivery(customer,id,5,code)->>'proofRejected'='true';
 RESET ROLE;
 UPDATE logistics.parcel_requests SET proof_retry_after=NULL WHERE parcel_requests.id=id;
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 p:=logistics.confirm_customer_parcel_delivery(customer,id,5,code);
 ASSERT p->>'status'='delivered' AND (p->>'revision')::bigint=6 AND NOT p ? 'handoffCode';
 ASSERT logistics.confirm_customer_parcel_delivery(customer,id,5,code)=p;
 ASSERT NOT EXISTS(SELECT FROM jsonb_array_elements(logistics.captain_list_parcels(captain)) item
   WHERE (item->>'id')::bigint=id AND item ? 'handoffCode');
 ASSERT to_regprocedure('logistics.captain_transition_parcel_before_proof(uuid,bigint,bigint,text)') IS NULL;
END;
$$;
ROLLBACK;
