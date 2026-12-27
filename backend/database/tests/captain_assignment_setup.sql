\set ON_ERROR_STOP on
BEGIN;
INSERT INTO identity.people(id) VALUES (98411),(98412),(98413),(98414);
INSERT INTO identity.identity_links(provider_subject,person_id) VALUES
 ('98411000-0000-4000-8000-000000000001',98411),
 ('98412000-0000-4000-8000-000000000001',98412),
 ('98413000-0000-4000-8000-000000000001',98413),
 ('98414000-0000-4000-8000-000000000001',98414);
INSERT INTO merchants.merchants(id,person_id,state) VALUES (98412,98412,'active');
INSERT INTO operators.operators(id,person_id,state) VALUES (98413,98413,'active');
INSERT INTO fulfillment.captains(person_id,active,available_until) VALUES(98414,true,clock_timestamp()+interval '1 hour');
DO $$
DECLARE store bigint; city bigint; area bigint;
BEGIN
 city:=geography.create_city('98413000-0000-4000-8000-000000000001','YE','مدينة التعيين');
 area:=geography.create_service_area('98413000-0000-4000-8000-000000000001',city,'منطقة التعيين');
 store:=merchants.create_draft('98412000-0000-4000-8000-000000000001',gen_random_uuid(),'متجر التعيين');
 IF to_regprocedure('merchants.save_categorized_draft(uuid,bigint,bigint,text,text,text,bigint,text)') IS NOT NULL THEN
  PERFORM merchants.save_categorized_draft('98412000-0000-4000-8000-000000000001',store,1,'متجر التعيين','عدن','شارع',(SELECT id FROM merchants.discovery_categories WHERE destination='stores' AND name_ar='البقالات والسوبر ماركت'),'submitted');
 ELSE
  PERFORM merchants.save_draft('98412000-0000-4000-8000-000000000001',store,1,'متجر التعيين','عدن','شارع','بقالة','submitted');
 END IF;
 PERFORM merchants.review_submission('98413000-0000-4000-8000-000000000001',store,2,'publish','');
 INSERT INTO commerce.orders(id,request_id,customer_person_id,store_id,status,currency,total_minor,
  handover_method,delivery_source,delivery_service_area_id,delivery_city_name,delivery_service_area_name,delivery_address,recipient_name)
 SELECT id,gen_random_uuid(),98411,store,'ready','YER',1000,'delivery','bthwani',area,'مدينة التعيين','منطقة التعيين','شارع','مستلم'
 FROM (VALUES(9841101),(9841102)) ids(id);
 INSERT INTO fulfillment.deliveries(order_id,stage,offer_expires_at)
 SELECT id,'offered',clock_timestamp()+interval '5 minutes' FROM commerce.orders WHERE id IN (9841101,9841102);
END;
$$;
COMMIT;
