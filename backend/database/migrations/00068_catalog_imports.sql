-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION catalog.offer_import_job(subject uuid, target_store bigint, action text, request_key uuid, commands jsonb, expected integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE job catalog.offer_import_jobs%ROWTYPE; command jsonb; receipt jsonb; target jsonb; updated bigint;
BEGIN
 IF NOT catalog.store_access(subject,target_store) THEN RETURN NULL; END IF;
 IF action<>'read' THEN
  PERFORM m.id FROM merchants.store_owners o JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
   JOIN identity.identity_links l ON l.person_id=m.person_id JOIN identity.store_access_grants g
   ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
   WHERE l.provider_subject=subject AND o.store_id=target_store FOR UPDATE OF m FOR SHARE OF o,l,g;
  IF NOT FOUND THEN RETURN NULL; END IF;
 END IF;
 IF action='read' THEN
  SELECT * INTO job FROM catalog.offer_import_jobs WHERE store_id=target_store
   ORDER BY (closed_at IS NULL) DESC,created_at DESC,id DESC LIMIT 1;
  IF NOT FOUND THEN RETURN '[]'::jsonb; END IF;
  RETURN jsonb_build_array(jsonb_build_object('requestId',job.id,'commands',job.commands,'next',job.next_index,
   'rejection',job.rejection,'closed',job.closed_at IS NOT NULL,'receipts',job.receipts));
 END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid THEN RETURN '400'::jsonb; END IF;
 IF action='create' THEN
  IF NOT catalog.valid_offer_import_commands(commands) THEN RETURN '400'::jsonb; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('catalog.offer-import:'||target_store::text,0));
  IF NOT catalog.store_access(subject,target_store) THEN RETURN NULL; END IF;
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
  IF NOT catalog.store_access(subject,target_store) THEN RETURN NULL; END IF;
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
     IF command ? 'measurement' THEN
      receipt:=catalog.create_measured_offer(subject,target_store,(command->>'variantId')::bigint,
       (command->>'requestId')::uuid,command->>'unit',(command->>'priceMinor')::bigint,
       command->>'currency',(command->>'stockQty')::integer,(command->>'available')::boolean,
       command->'measurement'->>'kind',(command->'measurement'->>'baseAmount')::bigint,
       (command->'measurement'->>'availableBase')::bigint,(command->'measurement'->>'rateMinor')::bigint);
     ELSE
     receipt:=catalog.create_catalogue_offer(subject,target_store,(command->>'variantId')::bigint,
      (command->>'requestId')::uuid,command->>'unit',(command->>'priceMinor')::bigint,
      command->>'currency',(command->>'stockQty')::integer,(command->>'available')::boolean);
     END IF;
    ELSE
     IF NOT EXISTS(SELECT FROM catalog.owner_items WHERE provider_subject=subject AND store_id=target_store
      AND id=(target->>'itemId')::bigint AND variant_id=(command->>'variantId')::bigint) THEN
      receipt:='404'::jsonb;
     ELSIF NOT EXISTS(SELECT FROM catalog.store_items i JOIN inventory.stock s ON s.id=i.stock_id
      WHERE i.id=(target->>'itemId')::bigint AND i.store_id=target_store
       AND i.unit=command->>'unit' AND s.available_qty=(command->>'stockQty')::integer) THEN
      receipt:='409'::jsonb;
     ELSE
      updated:=catalog.update_item(subject,target_store,(target->>'itemId')::bigint,(target->>'revision')::bigint,
       (command->>'priceMinor')::bigint,command->>'currency',(command->>'available')::boolean);
      IF updated=0 THEN receipt:='404'::jsonb;
      ELSIF updated<0 THEN receipt:='409'::jsonb;
      ELSE receipt:=jsonb_build_object('revision',updated::text); END IF;
     END IF;
    END IF;
    IF receipt IS NULL THEN RETURN NULL; END IF;
    IF jsonb_typeof(receipt)='number' AND receipt::text IN ('400','404','409') THEN
     UPDATE catalog.offer_import_jobs SET rejection=receipt::text::integer WHERE id=job.id RETURNING * INTO job;
    ELSIF jsonb_typeof(receipt)='object' THEN
     -- Persist the original item and revision in the same transaction as the
     -- offer mutation. Replayed steps return the recorded receipt.
     UPDATE catalog.offer_import_jobs SET next_index=next_index+1,rejection=NULL,
      receipts=receipts||jsonb_build_array(jsonb_build_object('index',expected,
       'itemId',coalesce((target->>'itemId')::bigint,(receipt->>'itemId')::bigint),
       'revision',(SELECT revision::text FROM catalog.store_items
        WHERE id=coalesce((target->>'itemId')::bigint,(receipt->>'itemId')::bigint)
         AND store_id=target_store)))
      WHERE id=job.id RETURNING * INTO job;
    ELSE RAISE EXCEPTION 'unexpected catalogue receipt'; END IF;
   END IF;
  END IF;
 ELSE RETURN '400'::jsonb;
 END IF;
 RETURN jsonb_build_object('requestId',job.id,'commands',job.commands,'next',job.next_index,
  'rejection',job.rejection,'closed',job.closed_at IS NOT NULL,'receipts',job.receipts);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.offer_import_job(subject uuid, target_store bigint, action text, request_key uuid, commands jsonb, expected integer) FROM PUBLIC;
GRANT ALL ON FUNCTION catalog.offer_import_job(subject uuid, target_store bigint, action text, request_key uuid, commands jsonb, expected integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION catalog.valid_import_fixed_pack(input jsonb) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE m jsonb; size bigint; available bigint; rate bigint; suffix text;
BEGIN
 m:=input->'measurement';
 IF jsonb_typeof(m) IS DISTINCT FROM 'object'
  OR NOT m ?& ARRAY['kind','baseAmount','availableBase','rateMinor']
  OR m-ARRAY['kind','baseAmount','availableBase','rateMinor']<>'{}'::jsonb
  OR jsonb_typeof(m->'kind') IS DISTINCT FROM 'string'
  OR m->>'kind' NOT IN ('mass','volume','length')
  OR jsonb_typeof(m->'baseAmount') IS DISTINCT FROM 'number'
  OR jsonb_typeof(m->'availableBase') IS DISTINCT FROM 'number'
  OR jsonb_typeof(m->'rateMinor') IS DISTINCT FROM 'number'
  OR m->>'baseAmount' !~ '^[1-9][0-9]{0,15}$'
  OR m->>'availableBase' !~ '^(0|[1-9][0-9]{0,15})$'
  OR m->>'rateMinor' !~ '^(0|[1-9][0-9]{0,15})$'
  OR jsonb_typeof(input->'stockQty') IS DISTINCT FROM 'number'
  OR jsonb_typeof(input->'priceMinor') IS DISTINCT FROM 'number'
  OR input->>'stockQty' !~ '^(0|[1-9][0-9]{0,9})$'
  OR input->>'priceMinor' !~ '^(0|[1-9][0-9]{0,15})$'
 THEN RETURN false; END IF;
 size:=(m->>'baseAmount')::bigint;
 available:=(m->>'availableBase')::bigint;
 rate:=(m->>'rateMinor')::bigint;
 IF size>9007199254740991 OR available>9007199254740991 OR rate>9007199254740991
  OR available%size<>0 OR available/size>2147483647
  OR (input->>'stockQty')::numeric<>available/size
  OR (input->>'priceMinor')::numeric IS DISTINCT FROM catalog.measured_price_minor(rate,size)::numeric
 THEN RETURN false; END IF;
 suffix:=CASE m->>'kind' WHEN 'mass' THEN 'غ' WHEN 'volume' THEN 'مل' ELSE 'مم' END;
 RETURN (input->>'unit') IS NOT DISTINCT FROM ('عبوة '||size::text||' '||suffix);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.valid_import_fixed_pack(input jsonb) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.valid_offer_import_base_commands(commands jsonb) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $_$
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
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.valid_offer_import_base_commands(commands jsonb) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.valid_offer_import_commands(commands jsonb) RETURNS boolean
    LANGUAGE plpgsql IMMUTABLE
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE c jsonb; target jsonb; normalized jsonb:='[]'; items bigint[]:='{}'; item bigint;
BEGIN
 IF commands IS NULL OR jsonb_typeof(commands)<>'array' THEN RETURN false; END IF;
 IF jsonb_array_length(commands) NOT BETWEEN 1 AND 100 THEN RETURN false; END IF;
 FOR c IN SELECT value FROM jsonb_array_elements(commands) LOOP
  IF jsonb_typeof(c)<>'object' THEN RETURN false; END IF;
  target:=c->'update';
  IF (c->'input') ? 'measurement' THEN
   IF target IS NOT NULL OR NOT catalog.valid_import_fixed_pack(c->'input') THEN RETURN false; END IF;
   c:=jsonb_set(c,'{input}',(c->'input')-'measurement');
  END IF;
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
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.valid_offer_import_commands(commands jsonb) FROM PUBLIC;
