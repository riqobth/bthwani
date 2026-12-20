-- +goose Up
CREATE TABLE inventory.purchase_batches (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 request_id uuid NOT NULL UNIQUE,
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 store_id bigint NOT NULL,
 supplier_id uuid NOT NULL REFERENCES inventory.suppliers(id),
 supplier_name text NOT NULL,
 lines_input jsonb NOT NULL,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX purchase_batches_store_page ON inventory.purchase_batches(store_id,created_at DESC,id DESC);
CREATE TABLE inventory.purchase_batch_lines (
 batch_id uuid NOT NULL REFERENCES inventory.purchase_batches(id),
 order_id uuid NOT NULL UNIQUE REFERENCES inventory.purchase_orders(id),
 PRIMARY KEY(batch_id,order_id)
);
REVOKE ALL ON inventory.purchase_batches,inventory.purchase_batch_lines FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_batch_json(b inventory.purchase_batches,progress boolean) RETURNS jsonb
LANGUAGE sql VOLATILE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('id',b.id,'requestId',b.request_id,'storeId',b.store_id,
 'supplierId',b.supplier_id,'supplier',b.supplier_name,'lines',coalesce((
  SELECT jsonb_agg(jsonb_build_object('orderId',p.id,'itemId',p.offer_id,'stockId',p.stock_id,
   'quantity',p.quantity,'unit',p.unit,'received',CASE WHEN progress THEN coalesce((
    SELECT sum(r.quantity) FROM inventory.purchase_order_receipts l
    JOIN inventory.stock_receipts r ON r.request_id=l.receipt_id WHERE l.order_id=p.id),0) ELSE 0 END)
   ORDER BY p.offer_id)
  FROM inventory.purchase_batch_lines l JOIN inventory.purchase_orders p ON p.id=l.order_id WHERE l.batch_id=b.id
 ),'[]'::jsonb));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.purchase_batch_json(inventory.purchase_batches,boolean) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.create_purchase_batch(subject uuid,target_store bigint,request_key uuid,supplier uuid,lines jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; s inventory.suppliers%ROWTYPE; b inventory.purchase_batches%ROWTYPE;
 line jsonb; normalized jsonb; result jsonb; item bigint; qty integer; seen bigint[]:='{}';
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR supplier IS NULL OR
  lines IS NULL OR jsonb_typeof(lines)<>'array' THEN RETURN '400'::jsonb; END IF;
 IF jsonb_array_length(lines) NOT BETWEEN 1 AND 50 THEN RETURN '400'::jsonb; END IF;
 FOR line IN SELECT value FROM jsonb_array_elements(lines) LOOP
  IF jsonb_typeof(line)<>'object' THEN RETURN '400'::jsonb; END IF;
  IF (SELECT count(*) FROM jsonb_object_keys(line))<>2 OR
   jsonb_typeof(line->'itemId') IS DISTINCT FROM 'number' OR jsonb_typeof(line->'quantity') IS DISTINCT FROM 'number' OR
   (line->>'itemId') !~ '^[1-9][0-9]{0,15}$' OR (line->>'quantity') !~ '^[1-9][0-9]{0,9}$'
  THEN RETURN '400'::jsonb; END IF;
  IF (line->>'itemId')::numeric>9007199254740991 OR (line->>'quantity')::numeric>2147483647 THEN RETURN '400'::jsonb; END IF;
  item:=(line->>'itemId')::bigint;
  IF item=ANY(seen) THEN RETURN '400'::jsonb; END IF;
  seen:=array_append(seen,item);
 END LOOP;
 SELECT jsonb_agg(value ORDER BY (value->>'itemId')::bigint) INTO normalized FROM jsonb_array_elements(lines);
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.purchase_batch:'||request_key::text,0));
 SELECT * INTO b FROM inventory.purchase_batches WHERE request_id=request_key;
 IF FOUND THEN
  IF (b.actor_id,b.store_id,b.supplier_id,b.lines_input) IS DISTINCT FROM (actor,target_store,supplier,normalized)
  THEN RETURN '409'::jsonb; END IF;
  RETURN inventory.purchase_batch_json(b,false);
 END IF;
 SELECT * INTO s FROM inventory.suppliers WHERE id=supplier AND store_id=target_store FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF NOT s.active THEN RETURN '409'::jsonb; END IF;
 -- The subtransaction rolls back the header and every previous line on any rejected child.
 BEGIN
  INSERT INTO inventory.purchase_batches(request_id,actor_id,store_id,supplier_id,supplier_name,lines_input)
   VALUES(request_key,actor,target_store,s.id,s.name,normalized) RETURNING * INTO b;
  FOR line IN SELECT value FROM jsonb_array_elements(normalized) LOOP
   item:=(line->>'itemId')::bigint; qty:=(line->>'quantity')::integer;
   result:=inventory.create_supplier_purchase(subject,target_store,item,gen_random_uuid(),s.id,s.name,qty);
   IF jsonb_typeof(result) IS DISTINCT FROM 'object' THEN
    RAISE EXCEPTION USING ERRCODE='P0001',MESSAGE=coalesce(result::text,'404');
   END IF;
   INSERT INTO inventory.purchase_batch_lines(batch_id,order_id) VALUES(b.id,(result->>'id')::uuid);
  END LOOP;
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM IN ('400','404','409') THEN RETURN SQLERRM::jsonb; END IF;
  RAISE;
 END;
 RETURN inventory.purchase_batch_json(b,false);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.create_purchase_batch(uuid,bigint,uuid,uuid,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.create_purchase_batch(uuid,bigint,uuid,uuid,jsonb) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_batch_page(subject uuid,target_store bigint,before_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE boundary inventory.purchase_batches%ROWTYPE;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF before_id IS NOT NULL THEN
  SELECT * INTO boundary FROM inventory.purchase_batches WHERE id=before_id AND store_id=target_store;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 END IF;
 RETURN coalesce((SELECT jsonb_agg(inventory.purchase_batch_json(r::inventory.purchase_batches,true) ORDER BY r.created_at DESC,r.id DESC)
  FROM (SELECT * FROM inventory.purchase_batches WHERE store_id=target_store AND
   (before_id IS NULL OR (created_at,id)<(boundary.created_at,boundary.id))
   ORDER BY created_at DESC,id DESC LIMIT 50) r),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.purchase_batch_page(uuid,bigint,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.purchase_batch_page(uuid,bigint,uuid) TO scope_runtime;
-- +goose Down
-- Preserve purchase evidence through forward recovery.
