\set ON_ERROR_STOP on
BEGIN;
SET LOCAL plpgsql.check_asserts=on;
DO $$
BEGIN
 ASSERT to_regclass('logistics.service_requests') IS NOT NULL, 'historical requests must remain';
 ASSERT to_regclass('logistics.service_documents') IS NOT NULL, 'private documents must remain';
 ASSERT to_regclass('logistics.service_correspondence_messages') IS NOT NULL, 'correspondence must remain';
 ASSERT NOT has_function_privilege('scope_runtime',
  'logistics.create_service_request(uuid,uuid,text,bigint,text,text,double precision,double precision,text,double precision,double precision)','EXECUTE');
 ASSERT NOT has_function_privilege('scope_runtime',
  'logistics.record_service_execution(uuid,bigint,bigint,uuid,text)','EXECUTE');
 ASSERT NOT has_function_privilege('scope_runtime',
  'logistics.send_service_correspondence(uuid,bigint,boolean,uuid,text)','EXECUTE');
 ASSERT has_function_privilege('scope_runtime',
  'logistics.approve_customer_parcel_quote(uuid,bigint,bigint)','EXECUTE'), 'parcel quotes must remain available';
END;
$$;
ROLLBACK;
