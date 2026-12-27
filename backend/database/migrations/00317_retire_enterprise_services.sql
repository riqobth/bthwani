-- +goose Up
-- Retire the generic enterprise workflow and revoke runtime access.
-- Local development records may be discarded when rebuilding the schema.
REVOKE EXECUTE ON FUNCTION
 logistics.save_service_policy(uuid,text,bigint,text,boolean,boolean,text[],text,text),
 logistics.list_service_policies(uuid,boolean,text),
 logistics.create_service_request(uuid,uuid,text,bigint,text,text,double precision,double precision,text,double precision,double precision),
 logistics.service_request_for_actor(uuid,bigint,boolean),
 logistics.service_request_for_customer_key(uuid,uuid),
 logistics.list_service_requests(uuid,boolean,bigint),
 logistics.upload_service_document(uuid,bigint,bigint,uuid,text,bytea),
 logistics.quote_service_request(uuid,bigint,bigint,uuid,bigint,text,text,timestamptz),
 logistics.accept_service_quote(uuid,bigint,bigint),
 logistics.cancel_service_request(uuid,bigint,bigint),
 logistics.read_service_document(uuid,bigint,bigint,boolean),
 logistics.record_service_execution(uuid,bigint,bigint,uuid,text),
 logistics.service_correspondence(uuid,bigint,boolean,bigint),
 logistics.send_service_correspondence(uuid,bigint,boolean,uuid,text)
 FROM scope_runtime;
-- +goose Down
-- Retirement is forward-only.
