-- +goose Up
-- Older completed rows have no recorded receipt. Preserve that uncertainty.
ALTER TABLE catalog.offer_import_jobs ADD COLUMN receipts jsonb NOT NULL DEFAULT '[]'::jsonb
 CHECK (jsonb_typeof(receipts)='array');
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.offer_import_job(subject uuid, target_store bigint, action text, request_key uuid, commands jsonb, expected integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
     IF command ? 'measurement' THEN
      receipt:=catalog.create_measured_shared_offer(subject,target_store,(command->>'variantId')::bigint,
       (command->>'requestId')::uuid,command->>'unit',(command->>'priceMinor')::bigint,
       command->>'currency',(command->>'stockQty')::integer,(command->>'available')::boolean,
       command->'measurement'->>'kind',(command->'measurement'->>'baseAmount')::bigint,
       (command->'measurement'->>'availableBase')::bigint,(command->'measurement'->>'rateMinor')::bigint);
     ELSE
     receipt:=catalog.create_shared_catalogue_offer(subject,target_store,(command->>'variantId')::bigint,
      (command->>'requestId')::uuid,command->>'unit',(command->>'priceMinor')::bigint,
      command->>'currency',(command->>'stockQty')::integer,(command->>'available')::boolean);
     END IF;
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
