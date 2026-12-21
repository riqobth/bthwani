\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
INSERT INTO identity.people(id) VALUES (97101),(97102);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('97101000-0000-4000-8000-000000000001',97101),('97102000-0000-4000-8000-000000000002',97102);
INSERT INTO mobility.rides(customer_person_id,pickup_area_id,pickup_address,dropoff_area_id,dropoff_address,vehicle_class,status)
 SELECT 97101,1,'a',2,'b','economy','cancelled' FROM generate_series(1,22);
INSERT INTO mobility.rides(customer_person_id,pickup_area_id,pickup_address,dropoff_area_id,dropoff_address,vehicle_class)
 VALUES (97101,1,'a',2,'b','economy'),(97102,1,'a',2,'b','economy');
INSERT INTO logistics.parcel_requests(customer_person_id,pickup_area_id,pickup_address,dropoff_area_id,dropoff_address,recipient_name,parcel_description,status)
 SELECT 97101,1,'a',2,'b','c','d','cancelled' FROM generate_series(1,22);
INSERT INTO logistics.parcel_requests(customer_person_id,pickup_area_id,pickup_address,dropoff_area_id,dropoff_address,recipient_name,parcel_description)
 VALUES (97101,1,'a',2,'b','c','d'),(97102,1,'a',2,'b','c','d');
DO $$
DECLARE
 subject uuid:='97101000-0000-4000-8000-000000000001';
 foreign_subject uuid:='97102000-0000-4000-8000-000000000002';
 page jsonb; cursor_id bigint; first_id bigint;
BEGIN
 page:=mobility.customer_ride_history(subject,NULL,NULL);
 ASSERT jsonb_array_length(page->'active')=1 AND jsonb_array_length(page->'items')=20 AND (page->>'more')::boolean;
 first_id:=(page->'items'->0->>'id')::bigint;
 cursor_id:=(page->'items'->19->>'id')::bigint;
 page:=mobility.customer_ride_history(subject,cursor_id,NULL);
 ASSERT jsonb_array_length(page->'items')=2 AND NOT (page->>'more')::boolean;
 ASSERT (page->'items'->0->>'id')::bigint<cursor_id;
 page:=mobility.customer_ride_history(subject,NULL,first_id);
 ASSERT jsonb_array_length(page->'items')=1;
 ASSERT jsonb_array_length(mobility.customer_ride_history(foreign_subject,NULL,first_id)->'items')=0;
 ASSERT mobility.customer_ride_history('00000000-0000-0000-0000-000000000000',NULL,NULL) IS NULL;
 page:=logistics.customer_parcel_history(subject,NULL,NULL);
 ASSERT jsonb_array_length(page->'active')=1 AND jsonb_array_length(page->'items')=20 AND (page->>'more')::boolean;
 first_id:=(page->'items'->0->>'id')::bigint;
 cursor_id:=(page->'items'->19->>'id')::bigint;
 page:=logistics.customer_parcel_history(subject,cursor_id,NULL);
 ASSERT jsonb_array_length(page->'items')=2 AND NOT (page->>'more')::boolean;
 ASSERT (page->'items'->0->>'id')::bigint<cursor_id;
 ASSERT jsonb_array_length(logistics.customer_parcel_history(subject,NULL,first_id)->'items')=1;
 ASSERT jsonb_array_length(logistics.customer_parcel_history(foreign_subject,NULL,first_id)->'items')=0;
 ASSERT logistics.customer_parcel_history('00000000-0000-0000-0000-000000000000',NULL,NULL) IS NULL;
END $$;
ROLLBACK;
