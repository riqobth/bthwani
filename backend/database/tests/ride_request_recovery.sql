\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (96401),(96402),(96403);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('96401000-0000-4000-8000-000000000001',96401),
 ('96402000-0000-4000-8000-000000000001',96402),
 ('96403000-0000-4000-8000-000000000001',96403);
INSERT INTO operators.operators(id,person_id,state) VALUES (96401,96401,'active');
DO $$
DECLARE
 op uuid:='96401000-0000-4000-8000-000000000001';
 customer uuid:='96402000-0000-4000-8000-000000000001';
 other uuid:='96403000-0000-4000-8000-000000000001';
 req uuid:=gen_random_uuid(); city bigint; area bigint; r jsonb; cancelled jsonb;
BEGIN
 EXECUTE 'SET LOCAL ROLE scope_runtime';
 city:=geography.create_city(op,'YE','مدينة اختبار هوية الرحلة');
 area:=geography.create_service_area(op,city,'منطقة هوية الرحلة');
 r:=mobility.request_ride(customer,area,'منزل',area,'مكتب','economy',req);
 ASSERT mobility.request_ride(customer,area,'منزل قديم',area,'مكتب','economy') IS NOT NULL;
 ASSERT mobility.request_ride(customer,area,'منزل',area,'مكتب','economy',req)=r;
 ASSERT mobility.get_ride_submission(customer,req)=r AND mobility.get_ride_submission(other,req) IS NULL;
 BEGIN
  PERFORM mobility.request_ride(customer,area,'عنوان مختلف',area,'مكتب','economy',req);
  ASSERT false,'changed request';
 EXCEPTION WHEN unique_violation THEN NULL;
 END;
 BEGIN
  PERFORM mobility.request_ride(customer,area,'منزل',area,'مكتب','economy','00000000-0000-0000-0000-000000000000');
  ASSERT false,'nil request';
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 cancelled:=mobility.cancel_customer_ride(customer,(r->>'id')::bigint,1);
 ASSERT geography.update_service_area(op,area,1,'منطقة هوية الرحلة',false)=2;
 ASSERT mobility.request_ride(customer,area,'منزل',area,'مكتب','economy',req)=cancelled;
 ASSERT mobility.get_ride_submission(customer,req)=cancelled;
 BEGIN
  PERFORM mobility.request_ride(customer,area,'منزل',area,'مكتب','economy',gen_random_uuid());
  ASSERT false,'new request in inactive area';
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 ASSERT jsonb_array_length(mobility.list_customer_rides(customer))=2;
 ASSERT mobility.get_ride_submission(other,req) IS NULL;
END;
$$;
ROLLBACK;
