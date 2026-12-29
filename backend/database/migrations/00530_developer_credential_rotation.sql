-- +goose Up
-- Rotate under a row lock so competing requests cannot create multiple
-- replacements. The old token stops authenticating in the same transaction.
-- +goose StatementBegin
CREATE FUNCTION developer.rotate_credential(subject uuid, credential_id bigint, expected_revision bigint, new_prefix text, new_hash text) RETURNS jsonb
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
 UPDATE developer.api_credentials SET state='rotated',revision=revision+1 WHERE id=credential_id;
 RETURN jsonb_build_object('id',new_id,'ownerScope',old.owner_scope,'keyPrefix',new_prefix,
  'scopes',old.scopes,'revision',1);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION developer.rotate_credential(subject uuid, credential_id bigint, expected_revision bigint, new_prefix text, new_hash text) FROM PUBLIC;
GRANT ALL ON FUNCTION developer.rotate_credential(subject uuid, credential_id bigint, expected_revision bigint, new_prefix text, new_hash text) TO scope_runtime;
