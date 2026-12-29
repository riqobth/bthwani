-- +goose Up
CREATE TABLE developer.management_requests (
 request_id uuid PRIMARY KEY CHECK(request_id<>'00000000-0000-0000-0000-000000000000'::uuid),
 actor_person_id bigint NOT NULL REFERENCES identity.people(id),
 kind text NOT NULL CHECK(kind IN ('credential','webhook')),
 owner_scope text,
 resource_id bigint,
 abandoned boolean NOT NULL DEFAULT false,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK((abandoned AND resource_id IS NULL AND owner_scope IS NULL) OR
       (NOT abandoned AND owner_scope IS NOT NULL))
);
REVOKE ALL ON developer.management_requests FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION developer.reserve_management_request(subject uuid, request_id uuid, request_kind text, target_scope text) RETURNS void
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; capability text;
BEGIN
 capability:=CASE request_kind WHEN 'credential' THEN 'credentials_manage' WHEN 'webhook' THEN 'webhooks_manage' END;
 IF capability IS NULL OR NOT developer.has_scope_grant(subject,capability,target_scope) THEN
  RAISE EXCEPTION 'Developer access denied' USING ERRCODE='42501';
 END IF;
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject;
 INSERT INTO developer.management_requests(request_id,actor_person_id,kind,owner_scope)
 VALUES(request_id,actor,request_kind,target_scope) ON CONFLICT DO NOTHING;
 IF NOT FOUND THEN RAISE EXCEPTION 'Management request already resolved' USING ERRCODE='PT409'; END IF;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.reserve_management_request(subject uuid, request_id uuid, request_kind text, target_scope text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION developer.create_credential_request(subject uuid, request_id uuid, target_owner_scope text, new_prefix text, new_hash text, target_scopes text[], target_expires_at timestamptz) RETURNS bigint
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result_id bigint;
BEGIN
 PERFORM developer.reserve_management_request(subject,request_id,'credential',target_owner_scope);
 result_id:=developer.create_credential(subject,target_owner_scope,new_prefix,new_hash,target_scopes,target_expires_at);
 UPDATE developer.management_requests r SET resource_id=result_id WHERE r.request_id=create_credential_request.request_id;
 RETURN result_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.create_credential_request(subject uuid, request_id uuid, target_owner_scope text, new_prefix text, new_hash text, target_scopes text[], target_expires_at timestamptz) FROM PUBLIC;
GRANT ALL ON FUNCTION developer.create_credential_request(subject uuid, request_id uuid, target_owner_scope text, new_prefix text, new_hash text, target_scopes text[], target_expires_at timestamptz) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION developer.create_webhook_request(subject uuid, request_id uuid, target_owner_scope text, target_url text, target_events text[], secret_hash text, secret_ciphertext text) RETURNS bigint
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE result_id bigint;
BEGIN
 PERFORM developer.reserve_management_request(subject,request_id,'webhook',target_owner_scope);
 result_id:=developer.create_webhook_endpoint(subject,target_owner_scope,target_url,target_events,secret_hash,secret_ciphertext);
 UPDATE developer.management_requests r SET resource_id=result_id WHERE r.request_id=create_webhook_request.request_id;
 RETURN result_id;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.create_webhook_request(subject uuid, request_id uuid, target_owner_scope text, target_url text, target_events text[], secret_hash text, secret_ciphertext text) FROM PUBLIC;
GRANT ALL ON FUNCTION developer.create_webhook_request(subject uuid, request_id uuid, target_owner_scope text, target_url text, target_events text[], secret_hash text, secret_ciphertext text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION developer.resolve_management_request(subject uuid, target_request uuid, request_kind text, abandon boolean) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; capability text; entry developer.management_requests%ROWTYPE; resource_state text; resource_revision bigint; prefix text;
BEGIN
 capability:=CASE request_kind WHEN 'credential' THEN 'credentials_manage' WHEN 'webhook' THEN 'webhooks_manage' END;
 IF capability IS NULL OR NOT developer.has_grant(subject,capability) OR target_request IS NULL
  OR target_request='00000000-0000-0000-0000-000000000000'::uuid THEN
  RAISE EXCEPTION 'Developer access denied' USING ERRCODE='42501';
 END IF;
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject;
 IF abandon THEN
  INSERT INTO developer.management_requests(request_id,actor_person_id,kind,abandoned)
  VALUES(target_request,actor,request_kind,true) ON CONFLICT DO NOTHING;
 END IF;
 SELECT * INTO entry FROM developer.management_requests r WHERE r.request_id=target_request;
 IF NOT FOUND THEN RETURN jsonb_build_object('state','absent'); END IF;
 IF entry.actor_person_id<>actor OR entry.kind<>request_kind
  OR (NOT entry.abandoned AND NOT developer.has_scope_grant(subject,capability,entry.owner_scope)) THEN
  RAISE EXCEPTION 'Developer access denied' USING ERRCODE='42501';
 END IF;
 IF entry.abandoned THEN RETURN jsonb_build_object('state','abandoned'); END IF;
 IF request_kind='credential' THEN
  SELECT state,revision,key_prefix INTO resource_state,resource_revision,prefix FROM developer.api_credentials WHERE id=entry.resource_id;
 ELSE
  SELECT state,revision INTO resource_state,resource_revision FROM developer.webhook_endpoints WHERE id=entry.resource_id;
 END IF;
 RETURN jsonb_build_object('state','created','resourceState',resource_state,'resourceId',entry.resource_id,
  'revision',resource_revision,'keyPrefix',prefix);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.resolve_management_request(subject uuid, target_request uuid, request_kind text, abandon boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION developer.resolve_management_request(subject uuid, target_request uuid, request_kind text, abandon boolean) TO scope_runtime;
