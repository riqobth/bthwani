-- +goose Up
CREATE TABLE identity.store_support_requests (
 request_id uuid PRIMARY KEY,
 subject uuid NOT NULL,
 actor bigint,
 command_hash bytea NOT NULL CHECK (octet_length(command_hash)=32),
 rejected_status integer CHECK (rejected_status IN (400,403,404,409))
);
ALTER FUNCTION identity.grant_store_support_access(uuid,bigint,bigint,bigint,uuid,integer,text)
 RENAME TO grant_store_support_access_unfenced;
ALTER FUNCTION identity.revoke_store_support_access(uuid,bigint,bigint,bigint,uuid,text)
 RENAME TO revoke_store_support_access_unfenced;
-- +goose StatementBegin
DO $$
BEGIN
 EXECUTE 'REVOKE ALL ON FUNCTION identity.grant_store_support_access_unfenced(uuid,bigint,bigint,bigint,uuid,integer,text) FROM scope_runtime';
 EXECUTE 'REVOKE ALL ON FUNCTION identity.revoke_store_support_access_unfenced(uuid,bigint,bigint,bigint,uuid,text) FROM scope_runtime';
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION identity.execute_store_support_request(subject uuid,request_key uuid,operation text,target_store bigint,target_case bigint,support_person bigint,grant_id bigint,expected bigint,ttl_seconds integer,reason text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE previous identity.store_support_requests%ROWTYPE; actor bigint; payload bytea; result jsonb;
BEGIN
 IF subject IS NULL OR request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
  OR operation IS NULL OR operation NOT IN ('grant','revoke') THEN RETURN '503'::jsonb; END IF;
 actor:=identity.store_support_owner(subject,target_store);
 IF actor IS NULL THEN RETURN '-404'::jsonb; END IF;
 payload:=sha256(convert_to(jsonb_build_array(operation,target_store,target_case,support_person,grant_id,expected,ttl_seconds,reason)::text,'UTF8'));
 PERFORM pg_advisory_xact_lock(hashtextextended('identity:store-support-request:'||request_key::text,0));
 SELECT * INTO previous FROM identity.store_support_requests r WHERE r.request_id=request_key;
 IF FOUND THEN
  IF previous.subject IS DISTINCT FROM subject OR previous.actor IS DISTINCT FROM actor
   OR previous.command_hash IS DISTINCT FROM payload THEN RETURN '503'::jsonb; END IF;
  IF previous.rejected_status IS NOT NULL THEN RETURN to_jsonb(previous.rejected_status); END IF;
 END IF;
 CASE operation
  WHEN 'grant' THEN result:=identity.grant_store_support_access_unfenced(subject,target_store,target_case,
   support_person,request_key,ttl_seconds,reason);
  WHEN 'revoke' THEN result:=identity.revoke_store_support_access_unfenced(subject,target_store,grant_id,
   expected,request_key,reason);
 END CASE;
 IF previous.request_id IS NULL THEN
  IF result IN ('400'::jsonb,'403'::jsonb,'404'::jsonb,'409'::jsonb)
   AND EXISTS (SELECT FROM identity.support_temporary_grant_events e WHERE e.request_id=request_key)
   THEN RETURN '503'::jsonb; END IF;
  INSERT INTO identity.store_support_requests(request_id,subject,actor,command_hash,rejected_status)
  VALUES(request_key,subject,actor,payload,CASE WHEN result IN ('400'::jsonb,'403'::jsonb,'404'::jsonb,'409'::jsonb)
   THEN (result::text)::integer END);
 ELSIF result IN ('400'::jsonb,'403'::jsonb,'404'::jsonb,'409'::jsonb) THEN
  RETURN '503'::jsonb;
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.execute_store_support_request(subject uuid,request_key uuid,operation text,target_store bigint,target_case bigint,support_person bigint,grant_id bigint,expected bigint,ttl_seconds integer,reason text) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION identity.grant_store_support_access(subject uuid,target_store bigint,target_case bigint,support_person bigint,request_key uuid,ttl_seconds integer,reason text) RETURNS jsonb
 LANGUAGE sql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT identity.execute_store_support_request(subject,request_key,'grant',target_store,target_case,support_person,NULL,NULL,ttl_seconds,reason);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.grant_store_support_access(subject uuid,target_store bigint,target_case bigint,support_person bigint,request_key uuid,ttl_seconds integer,reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.grant_store_support_access(subject uuid,target_store bigint,target_case bigint,support_person bigint,request_key uuid,ttl_seconds integer,reason text) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION identity.revoke_store_support_access(subject uuid,target_store bigint,grant_id bigint,expected bigint,request_key uuid,reason text) RETURNS jsonb
 LANGUAGE sql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT identity.execute_store_support_request(subject,request_key,'revoke',target_store,NULL,NULL,grant_id,expected,NULL,reason);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION identity.revoke_store_support_access(subject uuid,target_store bigint,grant_id bigint,expected bigint,request_key uuid,reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION identity.revoke_store_support_access(subject uuid,target_store bigint,grant_id bigint,expected bigint,request_key uuid,reason text) TO scope_runtime;
