-- +goose Up
ALTER TABLE developer.api_credentials ADD COLUMN rotated_from_id bigint
 REFERENCES developer.api_credentials(id);
CREATE UNIQUE INDEX api_credentials_rotated_from_idx ON developer.api_credentials(rotated_from_id)
 WHERE rotated_from_id IS NOT NULL;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION developer.rotate_credential(subject uuid, credential_id bigint, expected_revision bigint, new_prefix text, new_hash text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE old developer.api_credentials%ROWTYPE; new_id bigint;
BEGIN
 SELECT * INTO old FROM developer.api_credentials WHERE id=credential_id FOR UPDATE;
 IF NOT FOUND OR NOT developer.has_scope_grant(subject,'credentials_manage',old.owner_scope) THEN
  RAISE EXCEPTION 'Developer credential access denied' USING ERRCODE='42501';
 END IF;
 IF old.revision<>expected_revision OR old.state<>'active'
  OR (old.expires_at IS NOT NULL AND old.expires_at<=clock_timestamp()) THEN
  RAISE EXCEPTION 'Credential conflict' USING ERRCODE='PT409';
 END IF;
 new_id:=developer.create_credential(subject,old.owner_scope,new_prefix,new_hash,old.scopes,old.expires_at);
 UPDATE developer.api_credentials SET rotated_from_id=credential_id WHERE id=new_id;
 UPDATE developer.api_credentials SET state='rotated',revision=revision+1 WHERE id=credential_id;
 PERFORM developer.record_management_event(subject,old.owner_scope,'credential.rotated',credential_id,old.revision+1);
 RETURN jsonb_build_object('id',new_id,'ownerScope',old.owner_scope,'keyPrefix',new_prefix,
  'scopes',old.scopes,'revision',1);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.rotate_credential(subject uuid, credential_id bigint, expected_revision bigint, new_prefix text, new_hash text) FROM PUBLIC;
GRANT ALL ON FUNCTION developer.rotate_credential(subject uuid, credential_id bigint, expected_revision bigint, new_prefix text, new_hash text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION developer.credential_page(subject uuid, target_scope text, before_id bigint, target_id bigint) RETURNS TABLE(id bigint,owner_scope text,key_prefix text,scopes text[],state text,expires_at timestamptz,
 revision bigint,created_at timestamptz,revoked_at timestamptz,replacement_id bigint)
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF NOT developer.has_grant(subject,'credentials_manage') THEN
  RAISE EXCEPTION 'Developer credential access denied' USING ERRCODE='42501';
 END IF;
 RETURN QUERY SELECT c.id,c.owner_scope,c.key_prefix,c.scopes,c.state,c.expires_at,c.revision,c.created_at,c.revoked_at,n.id
 FROM developer.api_credentials c LEFT JOIN developer.api_credentials n ON n.rotated_from_id=c.id
 WHERE (target_scope IS NULL OR c.owner_scope=target_scope) AND (before_id IS NULL OR c.id<before_id)
  AND (target_id IS NULL OR c.id=target_id) AND developer.has_scope_grant(subject,'credentials_manage',c.owner_scope)
 ORDER BY c.id DESC LIMIT 200;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.credential_page(subject uuid, target_scope text, before_id bigint, target_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION developer.credential_page(subject uuid, target_scope text, before_id bigint, target_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION developer.webhook_page(subject uuid, target_scope text, before_id bigint) RETURNS TABLE(id bigint,owner_scope text,destination_url text,events text[],state text,revision bigint,created_at timestamptz,updated_at timestamptz)
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF NOT developer.has_grant(subject,'webhooks_manage') THEN
  RAISE EXCEPTION 'Developer webhook access denied' USING ERRCODE='42501';
 END IF;
 RETURN QUERY SELECT e.id,e.owner_scope,e.destination_url,e.events,e.state,e.revision,e.created_at,e.updated_at
 FROM developer.webhook_endpoints e WHERE (target_scope IS NULL OR e.owner_scope=target_scope)
  AND (before_id IS NULL OR e.id<before_id) AND developer.has_scope_grant(subject,'webhooks_manage',e.owner_scope)
 ORDER BY e.id DESC LIMIT 200;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.webhook_page(subject uuid, target_scope text, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION developer.webhook_page(subject uuid, target_scope text, before_id bigint) TO scope_runtime;
DROP FUNCTION developer.list_credentials(uuid,text);
DROP FUNCTION developer.list_webhook_endpoints(uuid,text);
