\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (96301),(96302);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('96301000-0000-4000-8000-000000000001',96301),
 ('96302000-0000-4000-8000-000000000001',96302);
INSERT INTO operators.operators(id,person_id,state) VALUES (96301,96301,'active');
DO $$
DECLARE
 op uuid:='96301000-0000-4000-8000-000000000001';
 customer uuid:='96302000-0000-4000-8000-000000000001';
 req uuid:=gen_random_uuid(); city bigint; a bigint; b bigint; p jsonb; r jsonb;
BEGIN
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 city:=geography.create_city(op,'YE','مدينة اختبار المناطق');
 a:=geography.create_service_area(op,city,'منطقة أولى');
 b:=geography.create_service_area(op,city,'منطقة ثانية');
 r:=mobility.request_ride(customer,a,'منزل',b,'مكتب','economy');
 ASSERT r->>'status'='requested';
 ASSERT mobility.request_ride(customer,a,'منزل',a,'منزل','economy') IS NOT NULL;
 p:=logistics.create_parcel_request(customer,a,'منزل',b,'مكتب','مستلم','مستندات',req);
 ASSERT p->>'status'='requested';
 BEGIN
  PERFORM mobility.request_ride(customer,a,'منزل',9007199254740991,'مكتب','economy');
  ASSERT false,'missing ride area';
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 BEGIN
  PERFORM logistics.create_parcel_request(customer,9007199254740991,'منزل',b,'مكتب','مستلم','وصف',gen_random_uuid());
  ASSERT false,'missing parcel area';
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 ASSERT geography.update_service_area(op,b,1,'منطقة ثانية',false)=2;
 BEGIN
  PERFORM mobility.request_ride(customer,a,'منزل',b,'مكتب','economy');
  ASSERT false,'inactive ride area';
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 BEGIN
  PERFORM logistics.create_parcel_request(customer,a,'منزل',b,'مكتب','مستلم','مستندات',gen_random_uuid());
  ASSERT false,'inactive parcel area';
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 ASSERT logistics.create_parcel_request(customer,a,'منزل',b,'مكتب','مستلم','مستندات',req)=p;
 BEGIN
  PERFORM logistics.create_parcel_request(customer,a,'منزل',b,'مكتب','مستلم','وصف مختلف',req);
  ASSERT false,'changed replay';
 EXCEPTION WHEN unique_violation THEN NULL;
 END;
 ASSERT geography.update_city(op,city,1,'YE','مدينة اختبار المناطق',false)=2;
 BEGIN
  PERFORM mobility.request_ride(customer,a,'منزل',a,'منزل','economy');
  ASSERT false,'inactive city';
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 ASSERT logistics.create_parcel_request(customer,a,'منزل',b,'مكتب','مستلم','مستندات',req)=p;
 ASSERT jsonb_array_length(mobility.list_customer_rides(customer))=2;
 ASSERT jsonb_array_length(logistics.list_customer_parcels(customer))=1;
 ASSERT NOT has_function_privilege('scope_runtime','geography.require_active_service_areas(bigint,bigint)','EXECUTE');
END;
$$;
ROLLBACK;
