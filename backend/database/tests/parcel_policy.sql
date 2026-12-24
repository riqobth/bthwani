\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (99511),(99512),(99513);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('99511000-0000-4000-8000-000000000001',99511),
 ('99512000-0000-4000-8000-000000000001',99512),
 ('99513000-0000-4000-8000-000000000001',99513);
INSERT INTO operators.operators(id,person_id,state) VALUES (99513,99513,'active');
INSERT INTO fulfillment.captains(person_id,active,available_until) VALUES (99512,true,now()+interval '1 hour');

DO $$
#variable_conflict use_variable
DECLARE
  customer uuid := '99511000-0000-4000-8000-000000000001';
  captain uuid := '99512000-0000-4000-8000-000000000001';
  operator_id uuid := '99513000-0000-4000-8000-000000000001';
  first_key uuid := gen_random_uuid();
  second_key uuid := gen_random_uuid();
  parcel_key uuid := gen_random_uuid();
  area_id bigint;
  city_id bigint;
  first_version bigint;
  second_version bigint;
  parcel_id bigint;
  revision bigint;
  p jsonb;
  policy jsonb;
  offer jsonb;
BEGIN
  ASSERT logistics.get_parcel_policy(customer,false)='null'::jsonb, 'no policy is seeded';
  ASSERT NOT has_table_privilege('scope_runtime','logistics.parcel_policy_versions','SELECT,INSERT,UPDATE,DELETE');
  ASSERT NOT has_table_privilege('scope_runtime','logistics.parcel_policy_head','SELECT,INSERT,UPDATE,DELETE');
  BEGIN
    PERFORM logistics.publish_parcel_policy(customer,first_key,0,ARRAY['documents'],ARRAY['small'],1000,ARRAY['recipient_refused']);
    ASSERT false, 'customer cannot publish policy';
  EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  city_id:=geography.create_city(operator_id,'YE','Parcel policy city');
  area_id:=geography.create_service_area(operator_id,city_id,'Parcel policy area');

  -- Unconfigured policy preserves the existing optional payload behavior.
  p:=logistics.create_parcel_request(customer,area_id,'P',area_id,'D','R','Historical',gen_random_uuid(),
    NULL,NULL,NULL,false,NULL,15,44,NULL,16,45);
  ASSERT (SELECT parcel_policy_version IS NULL FROM logistics.parcel_requests WHERE id=(p->>'id')::bigint);
  ASSERT p->'parcelPolicyVersion'='null'::jsonb AND p->'parcelPolicyReturnReasons'='null'::jsonb;

  policy:=logistics.publish_parcel_policy(operator_id,first_key,0,ARRAY['documents'],ARRAY['small'],1000,ARRAY['recipient_refused']);
  first_version:=(policy->>'version')::bigint;
  ASSERT first_version>0 AND logistics.get_parcel_policy(customer,false)=policy;
  ASSERT logistics.publish_parcel_policy(operator_id,first_key,0,ARRAY['documents'],ARRAY['small'],1000,ARRAY['recipient_refused'])=policy;
  BEGIN
    PERFORM logistics.publish_parcel_policy(operator_id,first_key,0,ARRAY['food'],ARRAY['small'],1000,ARRAY['recipient_refused']);
    ASSERT false, 'changed publication intent conflicts';
  EXCEPTION WHEN unique_violation THEN NULL; END;
  BEGIN
    PERFORM logistics.publish_parcel_policy(operator_id,gen_random_uuid(),0,ARRAY['documents'],ARRAY['small'],1000,ARRAY[]::text[]);
    ASSERT false, 'stale policy version conflicts';
  EXCEPTION WHEN serialization_failure THEN NULL; END;
  BEGIN
    PERFORM logistics.publish_parcel_policy(operator_id,gen_random_uuid(),first_version,ARRAY['invalid'],ARRAY['small'],1000,ARRAY[]::text[]);
    ASSERT false, 'invalid policy values rejected';
  EXCEPTION WHEN invalid_parameter_value THEN NULL; END;

  BEGIN
    PERFORM logistics.create_parcel_request(customer,area_id,'P',area_id,'D','R','Missing',gen_random_uuid(),
      NULL,'small',1000,false,NULL,15,44,NULL,16,45);
    ASSERT false, 'missing policy attributes rejected';
  EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
  BEGIN
    PERFORM logistics.create_parcel_request(customer,area_id,'P',area_id,'D','R','Wrong',gen_random_uuid(),
      'food','small',1000,false,NULL,15,44,NULL,16,45);
    ASSERT false, 'disallowed item rejected';
  EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
  BEGIN
    PERFORM logistics.create_parcel_request(customer,area_id,'P',area_id,'D','R','Wrong',gen_random_uuid(),
      'documents','large',1000,false,NULL,15,44,NULL,16,45);
    ASSERT false, 'disallowed size rejected';
  EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
  BEGIN
    PERFORM logistics.create_parcel_request(customer,area_id,'P',area_id,'D','R','Wrong',gen_random_uuid(),
      'documents','small',1001,false,NULL,15,44,NULL,16,45);
    ASSERT false, 'overweight request rejected';
  EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
  p:=logistics.create_parcel_request(customer,area_id,'P',area_id,'D','R','Valid',parcel_key,
    'documents','small',1000,false,NULL,15,44,NULL,16,45);
  parcel_id:=(p->>'id')::bigint;
  ASSERT (SELECT parcel_policy_version=first_version FROM logistics.parcel_requests WHERE id=parcel_id);
  ASSERT (p->>'parcelPolicyVersion')::bigint=first_version
    AND p->'parcelPolicyReturnReasons'='["recipient_refused"]'::jsonb;

  policy:=logistics.publish_parcel_policy(operator_id,second_key,first_version,ARRAY['electronics'],ARRAY['large'],2000,ARRAY['damaged']);
  second_version:=(policy->>'version')::bigint;
  ASSERT second_version>first_version;
  -- A replay is checked against its original intent, not the new policy.
  p:=logistics.create_parcel_request(customer,area_id,'P',area_id,'D','R','Valid',parcel_key,
    'documents','small',1000,false,NULL,15,44,NULL,16,45);
  ASSERT (p->>'id')::bigint=parcel_id;
  BEGIN
    PERFORM logistics.create_parcel_request(customer,area_id,'P',area_id,'D','R','Valid',parcel_key,
      'electronics','large',2000,false,NULL,15,44,NULL,16,45);
    ASSERT false, 'changed payload conflicts even when the new policy permits it';
  EXCEPTION WHEN unique_violation THEN NULL; END;
  BEGIN
    UPDATE logistics.parcel_requests SET parcel_policy_version=second_version WHERE id=parcel_id;
    ASSERT false, 'committed policy cannot be changed';
  EXCEPTION WHEN serialization_failure THEN NULL; END;
  ASSERT (logistics.publish_parcel_policy(operator_id,first_key,0,ARRAY['documents'],ARRAY['small'],1000,ARRAY['recipient_refused'])->>'version')::bigint=first_version;

  p:=logistics.operator_update_parcel(parcel_id,1,'quoted',1000,'YER','');
  p:=logistics.approve_customer_parcel_quote(customer,parcel_id,(p->>'revision')::bigint);
  SELECT elem INTO offer FROM jsonb_array_elements(logistics.captain_list_parcels(captain)) elem
    WHERE (elem->>'id')::bigint=parcel_id;
  ASSERT offer IS NOT NULL AND NOT (offer ? 'parcelPolicyVersion') AND NOT (offer ? 'parcelPolicyReturnReasons'),
    'unassigned offers omit committed policy details';
  p:=logistics.captain_transition_parcel(captain,parcel_id,(p->>'revision')::bigint,'accept');
  ASSERT (p->>'parcelPolicyVersion')::bigint=first_version
    AND p->'parcelPolicyReturnReasons'='["recipient_refused"]'::jsonb;
  p:=logistics.captain_transition_parcel(captain,parcel_id,(p->>'revision')::bigint,'pickup');
  p:=logistics.captain_report_parcel_exception(captain,parcel_id,(p->>'revision')::bigint,'damaged','');
  revision:=(p->>'revision')::bigint;
  BEGIN
    PERFORM logistics.captain_transition_parcel(captain,parcel_id,revision,'mark_returned');
    ASSERT false, 'captain cannot return for an unapproved reason';
  EXCEPTION WHEN serialization_failure THEN NULL; END;
  BEGIN
    PERFORM logistics.operator_resolve_parcel_exception(parcel_id,revision,'returned','');
    ASSERT false, 'operator cannot return for an unapproved reason';
  EXCEPTION WHEN serialization_failure THEN NULL; END;
  p:=logistics.captain_transition_parcel(captain,parcel_id,revision,'retry_delivery');
  p:=logistics.captain_report_parcel_exception(captain,parcel_id,(p->>'revision')::bigint,'recipient_refused','');
  p:=logistics.captain_transition_parcel(captain,parcel_id,(p->>'revision')::bigint,'mark_returned');
  ASSERT p->>'status'='returned', 'original policy permits the original reason';
  SELECT elem INTO offer FROM jsonb_array_elements(logistics.operator_list_parcels()) elem
    WHERE (elem->>'id')::bigint=parcel_id;
  ASSERT (offer->>'parcelPolicyVersion')::bigint=first_version
    AND offer->'parcelPolicyReturnReasons'='["recipient_refused"]'::jsonb;

  p:=logistics.create_parcel_request(customer,area_id,'P2',area_id,'D2','R','New policy',gen_random_uuid(),
    'electronics','large',2000,false,NULL,15,44,NULL,16,45);
  parcel_id:=(p->>'id')::bigint;
  ASSERT (SELECT parcel_policy_version=second_version FROM logistics.parcel_requests WHERE id=parcel_id);
  p:=logistics.operator_update_parcel(parcel_id,1,'quoted',1000,'YER','');
  p:=logistics.approve_customer_parcel_quote(customer,parcel_id,(p->>'revision')::bigint);
  p:=logistics.captain_transition_parcel(captain,parcel_id,(p->>'revision')::bigint,'accept');
  p:=logistics.captain_transition_parcel(captain,parcel_id,(p->>'revision')::bigint,'pickup');
  p:=logistics.captain_report_parcel_exception(captain,parcel_id,(p->>'revision')::bigint,'damaged','');
  p:=logistics.operator_resolve_parcel_exception(parcel_id,(p->>'revision')::bigint,'returned','');
  ASSERT p->>'status'='returned', 'operator can return under the committed policy';
END;
$$;
ROLLBACK;
