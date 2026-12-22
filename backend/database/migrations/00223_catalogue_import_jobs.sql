-- +goose Up
CREATE TABLE catalog.offer_import_jobs (
 id uuid PRIMARY KEY,
 store_id bigint NOT NULL REFERENCES merchants.stores(id),
 created_by uuid NOT NULL,
 commands jsonb NOT NULL,
 next_index integer NOT NULL DEFAULT 0,
 rejection integer,
 created_at timestamptz NOT NULL DEFAULT now(),
 closed_at timestamptz,
 CHECK (jsonb_typeof(commands)='array' AND jsonb_array_length(commands) BETWEEN 1 AND 100),
 CHECK (next_index BETWEEN 0 AND jsonb_array_length(commands)),
 CHECK (rejection IS NULL OR rejection IN (400,404,409))
);
CREATE UNIQUE INDEX offer_import_one_open ON catalog.offer_import_jobs(store_id) WHERE closed_at IS NULL;
REVOKE ALL ON catalog.offer_import_jobs FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.valid_offer_import_commands(commands jsonb) RETURNS boolean
LANGUAGE plpgsql IMMUTABLE SET search_path=pg_catalog AS $$
DECLARE c jsonb; v jsonb; ids uuid[] := '{}'; variants bigint[] := '{}'; rid uuid; variant bigint;
BEGIN
 IF commands IS NULL OR jsonb_typeof(commands)<>'array' THEN RETURN false; END IF;
 IF jsonb_array_length(commands) NOT BETWEEN 1 AND 100 THEN RETURN false; END IF;
 FOR c IN SELECT value FROM jsonb_array_elements(commands) LOOP
  IF jsonb_typeof(c)<>'object' OR NOT c ?& ARRAY['title','input'] OR c-ARRAY['title','input']<>'{}'::jsonb
   OR jsonb_typeof(c->'title')<>'string' OR char_length(c->>'title') NOT BETWEEN 1 AND 245
   OR c->>'title' ~ '[[:cntrl:]]' THEN RETURN false; END IF;
  v:=c->'input';
  IF jsonb_typeof(v)<>'object' OR NOT v ?& ARRAY['requestId','variantId','unit','priceMinor','currency','stockQty','available']
   OR v-ARRAY['requestId','variantId','unit','priceMinor','currency','stockQty','available']<>'{}'::jsonb
   OR jsonb_typeof(v->'requestId')<>'string' OR v->>'requestId' !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
   OR jsonb_typeof(v->'variantId')<>'number' OR v->>'variantId' !~ '^[0-9]{1,16}$'
   OR jsonb_typeof(v->'priceMinor')<>'number' OR v->>'priceMinor' !~ '^[0-9]{1,16}$'
   OR jsonb_typeof(v->'stockQty')<>'number' OR v->>'stockQty' !~ '^[0-9]{1,10}$'
   OR jsonb_typeof(v->'unit')<>'string' OR char_length(v->>'unit') NOT BETWEEN 1 AND 40
   OR v->>'unit'<>btrim(v->>'unit') OR v->>'unit' ~ '[[:cntrl:]]'
   OR jsonb_typeof(v->'currency')<>'string' OR v->>'currency' !~ '^[A-Z]{3}$'
   OR jsonb_typeof(v->'available')<>'boolean' THEN RETURN false; END IF;
  rid:=(v->>'requestId')::uuid; variant:=(v->>'variantId')::bigint;
  IF rid='00000000-0000-0000-0000-000000000000'::uuid OR variant NOT BETWEEN 1 AND 9007199254740991
   OR (v->>'priceMinor')::bigint>9007199254740991 OR (v->>'stockQty')::bigint>2147483647
   OR rid=ANY(ids) OR variant=ANY(variants) THEN RETURN false; END IF;
  ids:=array_append(ids,rid); variants:=array_append(variants,variant);
 END LOOP;
 RETURN true;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION catalog.offer_import_job(subject uuid,target_store bigint,action text,request_key uuid,commands jsonb,expected integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE job catalog.offer_import_jobs%ROWTYPE; command jsonb; receipt jsonb;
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
    receipt:=catalog.create_shared_catalogue_offer(subject,target_store,(command->>'variantId')::bigint,
     (command->>'requestId')::uuid,command->>'unit',(command->>'priceMinor')::bigint,
     command->>'currency',(command->>'stockQty')::integer,(command->>'available')::boolean);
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
REVOKE ALL ON FUNCTION catalog.valid_offer_import_commands(jsonb),catalog.offer_import_job(uuid,bigint,text,uuid,jsonb,integer) FROM PUBLIC,scope_runtime;
GRANT EXECUTE ON FUNCTION catalog.offer_import_job(uuid,bigint,text,uuid,jsonb,integer) TO scope_runtime;
-- +goose Down
-- Preserve import receipts and closed job evidence through forward recovery.
