\set ON_ERROR_STOP on
-- Run after v251 with the v250 assignment setup and two legacy assignments.
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
DO $$
BEGIN
 ASSERT (SELECT count(*) FROM fulfillment.deliveries WHERE order_id IN (9841101,9841102)
   AND captain_id=98414 AND stage='assigned' AND NOT assignment_fenced)=2;
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,revision,
   handover_method,delivery_source,delivery_service_area_id,delivery_city_name,delivery_service_area_name,delivery_address,recipient_name)
 SELECT 9841103,gen_random_uuid(),customer_person_id,store_id,status,currency,total_minor,1,
   handover_method,delivery_source,delivery_service_area_id,delivery_city_name,delivery_service_area_name,delivery_address,recipient_name
 FROM commerce.orders WHERE id=9841101;
 INSERT INTO fulfillment.deliveries(order_id,stage,offer_expires_at)
 VALUES(9841103,'offered',clock_timestamp()+interval '5 minutes');
 ASSERT fulfillment.transition('98414000-0000-4000-8000-000000000001',9841103,1,'claim',NULL)=-1;
 ASSERT (SELECT stage='offered' AND captain_id IS NULL FROM fulfillment.deliveries WHERE order_id=9841103);
 ASSERT fulfillment.transition('98414000-0000-4000-8000-000000000001',9841101,1,'decline',NULL)>0;
 ASSERT fulfillment.transition('98414000-0000-4000-8000-000000000001',9841103,1,'claim',NULL)=-1;
 ASSERT fulfillment.transition('98414000-0000-4000-8000-000000000001',9841102,1,'decline',NULL)>0;
 ASSERT fulfillment.transition('98414000-0000-4000-8000-000000000001',9841103,1,'claim',NULL)>0;
END;
$$;
ROLLBACK;
