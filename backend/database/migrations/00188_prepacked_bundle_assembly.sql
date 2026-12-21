-- +goose Up
CREATE TABLE inventory.bundle_assemblies (
 request_id uuid PRIMARY KEY CHECK(request_id<>'00000000-0000-0000-0000-000000000000'::uuid),
 store_id bigint NOT NULL, recipe_id uuid NOT NULL, output_item_id bigint NOT NULL,
 actor_id bigint NOT NULL REFERENCES identity.people(id), bundles integer NOT NULL CHECK(bundles BETWEEN 1 AND 10000),
 result jsonb NOT NULL CHECK(jsonb_typeof(result)='object'), recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 FOREIGN KEY(recipe_id,store_id) REFERENCES catalog.bundle_recipes(id,store_id),
 FOREIGN KEY(output_item_id,store_id) REFERENCES catalog.store_items(id,store_id)
);
REVOKE ALL ON inventory.bundle_assemblies FROM PUBLIC,scope_runtime;
ALTER TABLE inventory.movements
 ADD COLUMN assembly_id uuid REFERENCES inventory.bundle_assemblies(request_id),
 DROP CONSTRAINT movements_kind_check,
 DROP CONSTRAINT movement_quantity_basis,
 ADD CONSTRAINT movements_kind_check CHECK(kind IN ('opening','recount','unit_recount','reserve','release','consume',
  'transfer_in','transfer_out','receive','assembly_in','assembly_out')),
 ADD CONSTRAINT movement_quantity_basis CHECK((order_id IS NOT NULL OR transfer_id IS NOT NULL OR receipt_id IS NOT NULL
  OR shipment_event_id IS NOT NULL OR assembly_id IS NOT NULL)=(quantity IS NOT NULL)),
 ADD CONSTRAINT movement_assembly_identity CHECK((kind IN ('assembly_in','assembly_out'))=(assembly_id IS NOT NULL)),
 ADD CONSTRAINT movement_assembly_balance CHECK(
  (kind<>'assembly_in' OR available_after::bigint-available_before=quantity) AND
  (kind<>'assembly_out' OR available_before::bigint-available_after=quantity));
CREATE UNIQUE INDEX inventory_one_assembly_effect ON inventory.movements(assembly_id,stock_id) WHERE assembly_id IS NOT NULL;

-- +goose StatementBegin
CREATE FUNCTION inventory.assemble_bundle(subject uuid,target_store bigint,request_key uuid,recipe uuid,
 output_item bigint,bundles integer) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; prior inventory.bundle_assemblies%ROWTYPE; output_stock uuid; source_ids uuid[];
 demands bigint[]; current_ids uuid[]; s inventory.stock%ROWTYPE; i integer; needed bigint; untracked bigint;
 lines jsonb:='[]'::jsonb; receipt jsonb;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR recipe IS NULL
 OR output_item IS NULL OR output_item NOT BETWEEN 1 AND 9007199254740991 OR bundles IS NULL OR bundles NOT BETWEEN 1 AND 10000
 THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.bundle-assembly:'||request_key::text,0));
 SELECT * INTO prior FROM inventory.bundle_assemblies WHERE request_id=request_key;
 IF FOUND THEN
  IF (prior.store_id,prior.actor_id,prior.recipe_id,prior.output_item_id,prior.bundles)
   IS DISTINCT FROM (target_store,actor,recipe,output_item,bundles) THEN RETURN '409'::jsonb; END IF;
  RETURN prior.result;
 END IF;
 IF NOT EXISTS(SELECT FROM catalog.bundle_recipes WHERE id=recipe AND store_id=target_store) THEN RETURN '404'::jsonb; END IF;
 SELECT stock_id INTO output_stock FROM catalog.store_items WHERE id=output_item AND store_id=target_store;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT array_agg(stock_id ORDER BY stock_id),array_agg(demand ORDER BY stock_id)
 INTO source_ids,demands FROM (
  SELECT i.stock_id,sum(c.quantity::bigint*bundles::bigint) AS demand
  FROM catalog.bundle_recipe_components c JOIN catalog.store_items i ON i.id=c.item_id AND i.store_id=c.store_id
  WHERE c.recipe_id=recipe AND c.store_id=target_store GROUP BY i.stock_id
 ) d;
 IF source_ids IS NULL OR output_stock=ANY(source_ids) THEN RETURN '409'::jsonb; END IF;
 -- Checkout and stock writers lock physical identities before offers.
 PERFORM id FROM inventory.stock WHERE id=ANY(source_ids||ARRAY[output_stock]) ORDER BY id FOR UPDATE;
 PERFORM id FROM catalog.store_items WHERE store_id=target_store AND
  (id=output_item OR id IN (SELECT item_id FROM catalog.bundle_recipe_components WHERE recipe_id=recipe))
  ORDER BY id FOR SHARE;
 SELECT array_agg(DISTINCT i.stock_id ORDER BY i.stock_id) INTO current_ids
 FROM catalog.bundle_recipe_components c JOIN catalog.store_items i ON i.id=c.item_id AND i.store_id=c.store_id
 WHERE c.recipe_id=recipe AND c.store_id=target_store;
 IF current_ids IS DISTINCT FROM source_ids OR
  (SELECT stock_id FROM catalog.store_items WHERE id=output_item AND store_id=target_store) IS DISTINCT FROM output_stock
 THEN RETURN '409'::jsonb; END IF;
 IF EXISTS(SELECT FROM catalog.store_items WHERE stock_id=ANY(source_ids||ARRAY[output_stock])
  AND revision=9223372036854775807) THEN RETURN '409'::jsonb; END IF;
 FOR i IN 1..cardinality(source_ids) LOOP
  SELECT * INTO STRICT s FROM inventory.stock WHERE id=source_ids[i];
  SELECT s.available_qty::bigint-coalesce(sum(quantity::bigint),0) INTO untracked
   FROM inventory.stock_lot_balances WHERE stock_id=s.id;
  IF s.branch_id IS NOT NULL OR s.parent_stock_id IS NOT NULL OR demands[i]>2147483647 OR untracked<demands[i]
  THEN RETURN '409'::jsonb; END IF;
 END LOOP;
 SELECT * INTO STRICT s FROM inventory.stock WHERE id=output_stock;
 IF s.branch_id IS NOT NULL OR s.parent_stock_id IS NOT NULL OR s.available_qty::bigint+bundles>2147483647
 THEN RETURN '409'::jsonb; END IF;
 INSERT INTO inventory.bundle_assemblies(request_id,store_id,recipe_id,output_item_id,actor_id,bundles,result)
 VALUES(request_key,target_store,recipe,output_item,actor,bundles,'{}');
 FOR i IN 1..cardinality(source_ids) LOOP
  SELECT * INTO STRICT s FROM inventory.stock WHERE id=source_ids[i];
  needed:=demands[i];
  UPDATE inventory.stock SET available_qty=available_qty-needed::integer WHERE id=s.id;
  INSERT INTO inventory.movements(stock_id,kind,origin,previous_unit,unit,available_before,available_after,quantity,assembly_id)
   VALUES(s.id,'assembly_out','native',s.unit,s.unit,s.available_qty,s.available_qty-needed::integer,needed::integer,request_key);
  PERFORM catalog.bump_stock_offer_revisions(s.id);
  lines:=lines||jsonb_build_array(jsonb_build_object('stockId',s.id,'kind','assembly_out','quantity',needed,
   'availableBefore',s.available_qty,'availableAfter',s.available_qty-needed::integer));
 END LOOP;
 SELECT * INTO STRICT s FROM inventory.stock WHERE id=output_stock;
 UPDATE inventory.stock SET available_qty=available_qty+bundles WHERE id=s.id;
 INSERT INTO inventory.movements(stock_id,kind,origin,previous_unit,unit,available_before,available_after,quantity,assembly_id)
  VALUES(s.id,'assembly_in','native',s.unit,s.unit,s.available_qty,s.available_qty+bundles,bundles,request_key);
 PERFORM catalog.bump_stock_offer_revisions(s.id);
 lines:=lines||jsonb_build_array(jsonb_build_object('stockId',s.id,'kind','assembly_in','quantity',bundles,
  'availableBefore',s.available_qty,'availableAfter',s.available_qty+bundles));
 receipt:=jsonb_build_object('requestId',request_key,'storeId',target_store,'recipeId',recipe,'outputItemId',output_item,
  'bundles',bundles,'movements',lines);
 UPDATE inventory.bundle_assemblies SET result=receipt WHERE request_id=request_key;
 RETURN receipt;
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE FUNCTION inventory.owner_bundle_assembly(subject uuid,target_store bigint,request_key uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 RETURN coalesce((SELECT result FROM inventory.bundle_assemblies
  WHERE store_id=target_store AND request_id=request_key),'404'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.owner_bundle_assembly(uuid,bigint,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.owner_bundle_assembly(uuid,bigint,uuid) TO scope_runtime;
REVOKE ALL ON FUNCTION inventory.assemble_bundle(uuid,bigint,uuid,uuid,bigint,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.assemble_bundle(uuid,bigint,uuid,uuid,bigint,integer) TO scope_runtime;
-- +goose Down
-- Forward recovery preserves assembly movements and receipts.
