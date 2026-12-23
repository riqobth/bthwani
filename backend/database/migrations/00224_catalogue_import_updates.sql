-- +goose Up
-- Retain the original creation validation for previously approved commands.
ALTER FUNCTION catalog.valid_offer_import_commands(jsonb) RENAME TO valid_offer_import_base_commands;
-- +goose StatementBegin
CREATE FUNCTION catalog.valid_offer_import_commands(commands jsonb) RETURNS boolean
LANGUAGE plpgsql IMMUTABLE SET search_path=pg_catalog AS $$
DECLARE c jsonb; target jsonb; normalized jsonb:='[]'; items bigint[]:='{}'; item bigint;
BEGIN
 IF commands IS NULL OR jsonb_typeof(commands)<>'array' THEN RETURN false; END IF;
 IF jsonb_array_length(commands) NOT BETWEEN 1 AND 100 THEN RETURN false; END IF;
 FOR c IN SELECT value FROM jsonb_array_elements(commands) LOOP
  IF jsonb_typeof(c)<>'object' THEN RETURN false; END IF;
  target:=c->'update';
  IF target IS NOT NULL THEN
   IF jsonb_typeof(target)<>'object' OR NOT target ?& ARRAY['itemId','title','revision']
    OR target-ARRAY['itemId','title','revision']<>'{}'::jsonb
    OR jsonb_typeof(target->'itemId')<>'number' OR target->>'itemId' !~ '^[0-9]{1,16}$'
    OR jsonb_typeof(target->'title')<>'string' OR char_length(target->>'title') NOT BETWEEN 1 AND 245
    OR target->>'title' ~ '[[:cntrl:]]' OR jsonb_typeof(target->'revision')<>'string'
    OR target->>'revision' !~ '^[1-9][0-9]{0,17}$' THEN RETURN false; END IF;
   item:=(target->>'itemId')::bigint;
   IF item NOT BETWEEN 1 AND 9007199254740991 OR item=ANY(items) THEN RETURN false; END IF;
   items:=array_append(items,item);
  END IF;
  normalized:=normalized||jsonb_build_array(c-'update');
 END LOOP;
 RETURN catalog.valid_offer_import_base_commands(normalized);
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.offer_import_job(subject uuid,target_store bigint,action text,request_key uuid,commands jsonb,expected integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE job catalog.offer_import_jobs%ROWTYPE; command jsonb; receipt jsonb; target jsonb; updated bigint;
BEGIN
 IF NOT catalog.shared_store_access(subject,target_store) THEN RETURN NULL; END IF;
 IF action<>'read' THEN
  PERFORM m.id FROM merchants.store_owners o JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
   JOIN identity.identity_links l ON l.person_id=m.person_id JOIN identity.store_access_grants g
   ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
   WHERE l.provider_subject=subject AND o.store_id=target_store FOR UPDATE OF m FOR SHARE OF o,l,g;
  IF NOT FOUND THEN RETURN NULL; END IF;
 END IF;
 IF action='read' THEN
  SELECT * INTO job FROM catalog.offer_import_jobs WHERE store_id=target_store AND closed_at IS NULL;
  IF NOT FOUND THEN RETURN '[]'::jsonb; END IF;
  RETURN jsonb_build_array(jsonb_build_object('requestId',job.id,'commands',job.commands,'next',job.next_index,
   'rejection',job.rejection,'closed',false));
 END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid THEN RETURN '400'::jsonb; END IF;
 IF action='create' THEN
  IF NOT catalog.valid_offer_import_commands(commands) THEN RETURN '400'::jsonb; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('catalog.offer-import:'||target_store::text,0));
  IF NOT catalog.shared_store_access(subject,target_store) THEN RETURN NULL; END IF;
  SELECT * INTO job FROM catalog.offer_import_jobs WHERE id=request_key AND store_id=target_store FOR UPDATE;
  IF FOUND THEN
   IF job.commands<>commands THEN RETURN '409'::jsonb; END IF;
  ELSE
   IF EXISTS(SELECT FROM catalog.offer_import_jobs WHERE store_id=target_store AND closed_at IS NULL) THEN RETURN '409'::jsonb; END IF;
   INSERT INTO catalog.offer_import_jobs(id,store_id,created_by,commands)
    VALUES(request_key,target_store,subject,commands) ON CONFLICT(id) DO NOTHING RETURNING * INTO job;
   IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  END IF;
 ELSIF action IN ('advance','close') THEN
  SELECT * INTO job FROM catalog.offer_import_jobs WHERE id=request_key AND store_id=target_store FOR UPDATE;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  IF NOT catalog.shared_store_access(subject,target_store) THEN RETURN NULL; END IF;
  IF expected IS NULL OR expected<0 OR expected>jsonb_array_length(job.commands) THEN RETURN '400'::jsonb; END IF;
  IF action='close' THEN
   IF expected<>job.next_index THEN RETURN '409'::jsonb; END IF;
   IF job.closed_at IS NULL THEN
    UPDATE catalog.offer_import_jobs SET closed_at=now() WHERE id=job.id RETURNING * INTO job;
   END IF;
  ELSE
   IF job.closed_at IS NOT NULL THEN RETURN '409'::jsonb; END IF;
   IF expected>job.next_index THEN RETURN '409'::jsonb; END IF;
   IF expected=job.next_index AND expected<jsonb_array_length(job.commands) THEN
    command:=job.commands->expected->'input';
    target:=job.commands->expected->'update';
    IF target IS NULL THEN
     receipt:=catalog.create_shared_catalogue_offer(subject,target_store,(command->>'variantId')::bigint,
      (command->>'requestId')::uuid,command->>'unit',(command->>'priceMinor')::bigint,
      command->>'currency',(command->>'stockQty')::integer,(command->>'available')::boolean);
    ELSE
     IF NOT EXISTS(SELECT FROM catalog.owner_items WHERE provider_subject=subject AND store_id=target_store
      AND id=(target->>'itemId')::bigint AND shared_variant_id=(command->>'variantId')::bigint) THEN
      receipt:='404'::jsonb;
     ELSE
      updated:=catalog.update_item(subject,target_store,(target->>'itemId')::bigint,(target->>'revision')::bigint,
       target->>'title',command->>'unit',(command->>'priceMinor')::bigint,command->>'currency',
       (command->>'stockQty')::integer,(command->>'available')::boolean);
      IF updated=0 THEN receipt:='404'::jsonb;
      ELSIF updated<0 THEN receipt:='409'::jsonb;
      ELSE receipt:=jsonb_build_object('revision',updated::text); END IF;
     END IF;
    END IF;
    IF receipt IS NULL THEN RETURN NULL; END IF;
    IF jsonb_typeof(receipt)='number' AND receipt::text IN ('400','404','409') THEN
     UPDATE catalog.offer_import_jobs SET rejection=receipt::text::integer WHERE id=job.id RETURNING * INTO job;
    ELSIF jsonb_typeof(receipt)='object' THEN
     UPDATE catalog.offer_import_jobs SET next_index=next_index+1,rejection=NULL WHERE id=job.id RETURNING * INTO job;
    ELSE RAISE EXCEPTION 'unexpected catalogue receipt'; END IF;
   END IF;
  END IF;
 ELSE RETURN '400'::jsonb;
 END IF;
 RETURN jsonb_build_object('requestId',job.id,'commands',job.commands,'next',job.next_index,
  'rejection',job.rejection,'closed',job.closed_at IS NOT NULL);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.valid_offer_import_commands(jsonb) FROM PUBLIC,scope_runtime;
-- +goose Down
-- Preserve approved commands and updated offer evidence through forward recovery.
