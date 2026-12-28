-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION inventory.assemble_bundle_at_location(subject uuid, target_store bigint, request_key uuid, recipe uuid, output_item bigint, bundles integer, output_code text, branch uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,output_item) OR EXISTS(SELECT FROM catalog.bundle_recipe_components c WHERE c.recipe_id=recipe AND inventory.is_variable_offer(target_store,c.item_id)) THEN RETURN '404'::jsonb; END IF;
DECLARE actor bigint; prior inventory.bundle_assemblies%ROWTYPE; output_stock uuid; source_ids uuid[];
 demands bigint[]; current_ids uuid[]; output_root uuid; located_ids uuid[]; enabled boolean; s inventory.stock%ROWTYPE; i integer; needed bigint; untracked bigint;
 lines jsonb:='[]'::jsonb; receipt jsonb; lots jsonb; entry jsonb; trace jsonb:='[]'::jsonb;
 lot inventory.stock_lots%ROWTYPE; output_lot uuid; earliest date; taken bigint;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR recipe IS NULL
 OR output_item IS NULL OR output_item NOT BETWEEN 1 AND 9007199254740991 OR bundles IS NULL OR bundles NOT BETWEEN 1 AND 10000
 OR (output_code IS NOT NULL AND (char_length(output_code) NOT BETWEEN 1 AND 80 OR output_code<>btrim(output_code)
  OR output_code ~ '[[:cntrl:]]')) THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.bundle-assembly:'||request_key::text,0));
 SELECT * INTO prior FROM inventory.bundle_assemblies WHERE request_id=request_key;
 IF FOUND THEN
  IF (prior.store_id,prior.actor_id,prior.recipe_id,prior.output_item_id,prior.bundles,
      prior.result->'lotTrace'->'output'->>'code',prior.result->>'branchId')
   IS DISTINCT FROM (target_store,actor,recipe,output_item,bundles,output_code,branch::text) THEN RETURN '409'::jsonb; END IF;
  RETURN prior.result;
 END IF;
 IF NOT EXISTS(SELECT FROM catalog.bundle_recipes WHERE id=recipe AND store_id=target_store) THEN RETURN '404'::jsonb; END IF;
 SELECT stock_id INTO output_stock FROM catalog.store_items WHERE id=output_item AND store_id=target_store;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT array_agg(stock_id ORDER BY stock_id),array_agg(demand ORDER BY stock_id) INTO source_ids,demands FROM (
  SELECT i.stock_id,sum(c.quantity::bigint*bundles::bigint) AS demand
  FROM catalog.bundle_recipe_components c JOIN catalog.store_items i ON i.id=c.item_id AND i.store_id=c.store_id
  WHERE c.recipe_id=recipe AND c.store_id=target_store GROUP BY i.stock_id
 ) d;
 IF source_ids IS NULL OR output_stock=ANY(source_ids) THEN RETURN '409'::jsonb; END IF;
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
 output_root:=output_stock;
 IF branch IS NOT NULL THEN
  SELECT b.enabled INTO enabled FROM merchants.store_branches b
   WHERE b.store_id=target_store AND b.id=branch FOR SHARE;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  IF NOT enabled THEN RETURN '409'::jsonb; END IF;
  PERFORM id FROM inventory.stock WHERE parent_stock_id=ANY(source_ids||ARRAY[output_root])
   AND branch_id=branch AND branch_store_id=target_store ORDER BY parent_stock_id FOR UPDATE;
  SELECT array_agg(loc.id ORDER BY root.id) INTO located_ids
   FROM inventory.stock root LEFT JOIN inventory.stock loc ON loc.parent_stock_id=root.id
    AND loc.branch_id=branch AND loc.branch_store_id=target_store AND loc.unit=root.unit
   WHERE root.id=ANY(source_ids);
  IF located_ids IS NULL OR array_position(located_ids,NULL) IS NOT NULL THEN RETURN '409'::jsonb; END IF;
  source_ids:=located_ids;
  SELECT id INTO output_stock FROM inventory.stock WHERE parent_stock_id=output_root
   AND branch_id=branch AND branch_store_id=target_store;
 END IF;

 -- Validate all located sources before creating the output or writing movements.
 FOR i IN 1..cardinality(source_ids) LOOP
  SELECT * INTO STRICT s FROM inventory.stock WHERE id=source_ids[i];
  SELECT s.available_qty::bigint-coalesce(sum(quantity::bigint),0) INTO untracked
   FROM inventory.stock_lot_balances WHERE stock_id=s.id;
  IF demands[i]>2147483647 OR s.available_qty<demands[i]
   OR (output_code IS NULL AND untracked<demands[i]) THEN RETURN '409'::jsonb; END IF;
 END LOOP;
 IF output_stock IS NULL THEN
  SELECT * INTO STRICT s FROM inventory.stock WHERE id=output_root;
 ELSE
  SELECT * INTO STRICT s FROM inventory.stock WHERE id=output_stock;
 END IF;
 IF (branch IS NULL AND (s.branch_id IS NOT NULL OR s.parent_stock_id IS NOT NULL))
  OR (output_stock IS NOT NULL AND s.available_qty::bigint+bundles>2147483647)
 THEN RETURN '409'::jsonb; END IF;
 IF output_code IS NOT NULL AND EXISTS(SELECT FROM inventory.stock_lots
  WHERE root_stock_id=output_root AND code=output_code AND unit=s.unit) THEN RETURN '409'::jsonb; END IF;
 IF output_stock IS NULL THEN
  INSERT INTO inventory.stock(sku_id,unit,available_qty,parent_stock_id,branch_store_id,branch_id)
   VALUES(s.sku_id,s.unit,0,output_root,target_store,branch) RETURNING id INTO output_stock;
  INSERT INTO inventory.movements(stock_id,kind,origin,unit,available_after)
   VALUES(output_stock,'opening','native',s.unit,0);
 END IF;
 INSERT INTO inventory.bundle_assemblies(request_id,store_id,recipe_id,output_item_id,actor_id,bundles,result)
 VALUES(request_key,target_store,recipe,output_item,actor,bundles,'{}');
 FOR i IN 1..cardinality(source_ids) LOOP
  SELECT * INTO STRICT s FROM inventory.stock WHERE id=source_ids[i];
  needed:=demands[i];
  IF output_code IS NOT NULL THEN
   lots:=inventory.take_stock_lots(s.id,needed::integer,s.available_qty,false);
   SELECT coalesce(sum((v->>'quantity')::bigint),0) INTO taken FROM jsonb_array_elements(lots) v;
   IF taken<>needed THEN RAISE EXCEPTION 'Tracked input shortage' USING ERRCODE='40001'; END IF;
   FOR entry IN SELECT value FROM jsonb_array_elements(lots) LOOP
    SELECT * INTO STRICT lot FROM inventory.stock_lots WHERE id=(entry->>'lotId')::uuid;
    IF lot.root_stock_id<>coalesce(s.parent_stock_id,s.id) OR lot.unit<>s.unit OR lot.expires_on IS NULL OR
     lot.expires_on<timezone('Asia/Aden',clock_timestamp())::date THEN
     RAISE EXCEPTION 'Dated eligible input required' USING ERRCODE='40001'; END IF;
    earliest:=least(earliest,lot.expires_on);
    trace:=trace||jsonb_build_array(jsonb_build_object('stockId',s.id,'lotId',lot.id,'code',lot.code,
      'expiresOn',to_char(lot.expires_on,'YYYY-MM-DD'),'quantity',(entry->>'quantity')::integer));
    IF jsonb_array_length(trace)>100 THEN RAISE EXCEPTION 'Too many input lots' USING ERRCODE='40001'; END IF;
   END LOOP;
  END IF;
  UPDATE inventory.stock SET available_qty=available_qty-needed::integer WHERE id=s.id;
  INSERT INTO inventory.movements(stock_id,kind,origin,previous_unit,unit,available_before,available_after,quantity,assembly_id)
  VALUES(s.id,'assembly_out','native',s.unit,s.unit,s.available_qty,s.available_qty-needed::integer,needed::integer,request_key);
  PERFORM catalog.bump_stock_offer_revisions(coalesce(s.parent_stock_id,s.id));
  lines:=lines||jsonb_build_array(jsonb_build_object('stockId',s.id,'kind','assembly_out','quantity',needed,
   'availableBefore',s.available_qty,'availableAfter',s.available_qty-needed::integer));
 END LOOP;
 SELECT * INTO STRICT s FROM inventory.stock WHERE id=output_stock;
 UPDATE inventory.stock SET available_qty=available_qty+bundles WHERE id=s.id;
 INSERT INTO inventory.movements(stock_id,kind,origin,previous_unit,unit,available_before,available_after,quantity,assembly_id)
 VALUES(s.id,'assembly_in','native',s.unit,s.unit,s.available_qty,s.available_qty+bundles,bundles,request_key);
 PERFORM catalog.bump_stock_offer_revisions(coalesce(s.parent_stock_id,s.id));
 lines:=lines||jsonb_build_array(jsonb_build_object('stockId',s.id,'kind','assembly_in','quantity',bundles,
  'availableBefore',s.available_qty,'availableAfter',s.available_qty+bundles));
 receipt:=jsonb_build_object('requestId',request_key,'storeId',target_store,'recipeId',recipe,'outputItemId',output_item,
  'bundles',bundles,'movements',lines);
 IF branch IS NOT NULL THEN receipt:=receipt||jsonb_build_object('branchId',branch); END IF;
 IF output_code IS NOT NULL THEN
  IF earliest IS NULL THEN RAISE EXCEPTION 'Missing input expiry' USING ERRCODE='40001'; END IF;
  INSERT INTO inventory.stock_lots(root_stock_id,code,expires_on,unit)
  VALUES(output_root,output_code,earliest,s.unit) RETURNING id INTO output_lot;
  PERFORM inventory.put_stock_lots(output_stock,jsonb_build_array(jsonb_build_object('lotId',output_lot,'quantity',bundles)));
  receipt:=receipt||jsonb_build_object('lotTrace',jsonb_build_object('output',jsonb_build_object(
   'lotId',output_lot,'code',output_code,'expiresOn',to_char(earliest,'YYYY-MM-DD')),'inputs',trace));
 END IF;
 UPDATE inventory.bundle_assemblies SET result=receipt WHERE request_id=request_key;
 RETURN receipt;
EXCEPTION WHEN serialization_failure THEN
 RETURN '409'::jsonb;
END;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.assemble_bundle_at_location(subject uuid, target_store bigint, request_key uuid, recipe uuid, output_item bigint, bundles integer, output_code text, branch uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.assemble_bundle_at_location(subject uuid, target_store bigint, request_key uuid, recipe uuid, output_item bigint, bundles integer, output_code text, branch uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.assemble_bundle_with_lot(subject uuid, target_store bigint, request_key uuid, recipe uuid, output_item bigint, bundles integer, output_code text) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT inventory.assemble_bundle_at_location(subject,target_store,request_key,recipe,output_item,bundles,output_code,NULL);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.assemble_bundle_with_lot(subject uuid, target_store bigint, request_key uuid, recipe uuid, output_item bigint, bundles integer, output_code text) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.assemble_bundle_with_lot(subject uuid, target_store bigint, request_key uuid, recipe uuid, output_item bigint, bundles integer, output_code text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.owner_bundle_assembly(subject uuid, target_store bigint, request_key uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 RETURN coalesce((SELECT result FROM inventory.bundle_assemblies
  WHERE store_id=target_store AND request_id=request_key),'404'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.owner_bundle_assembly(subject uuid, target_store bigint, request_key uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.owner_bundle_assembly(subject uuid, target_store bigint, request_key uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.owner_bundle_availability_at_location(subject uuid, target_store bigint, items bigint[], units integer[], branch uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE matched integer; capacity bigint; enabled boolean;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF items IS NULL OR units IS NULL OR cardinality(items) NOT BETWEEN 1 AND 50
  OR cardinality(items)<>cardinality(units)
  OR (SELECT count(DISTINCT id) FROM unnest(items) id)<>cardinality(items)
  OR EXISTS(SELECT FROM unnest(items,units) r(id,qty)
   WHERE id IS NULL OR id NOT BETWEEN 1 AND 9007199254740991 OR qty IS NULL OR qty NOT BETWEEN 1 AND 10000)
 THEN RETURN '400'::jsonb; END IF;
 IF branch IS NOT NULL THEN
  SELECT b.enabled INTO enabled FROM merchants.store_branches b WHERE b.store_id=target_store AND b.id=branch;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  IF NOT enabled THEN RETURN '409'::jsonb; END IF;
 END IF;
 SELECT count(*)::integer INTO matched FROM catalog.store_items i
  WHERE i.store_id=target_store AND i.available AND i.id=ANY(items);
 IF matched<>cardinality(items) THEN RETURN '409'::jsonb; END IF;
 SELECT min(floor(coalesce(inventory.saleable_lot_qty(loc.id,loc.available_qty),0)::numeric/d.demand))::bigint
 INTO capacity FROM (
  SELECT i.stock_id,sum(r.qty::bigint) AS demand FROM unnest(items,units) r(id,qty)
  JOIN catalog.store_items i ON i.id=r.id AND i.store_id=target_store GROUP BY i.stock_id
 ) d JOIN inventory.stock root ON root.id=d.stock_id
 LEFT JOIN inventory.stock child ON child.parent_stock_id=root.id AND child.branch_id=branch
  AND child.branch_store_id=target_store AND child.unit=root.unit
 LEFT JOIN inventory.stock loc ON loc.id=CASE WHEN branch IS NULL THEN root.id ELSE child.id END;
 IF capacity IS NULL THEN RETURN '409'::jsonb; END IF;
 RETURN jsonb_build_object('maxBundles',greatest(0,capacity));
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.owner_bundle_availability_at_location(subject uuid, target_store bigint, items bigint[], units integer[], branch uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.owner_bundle_availability_at_location(subject uuid, target_store bigint, items bigint[], units integer[], branch uuid) TO scope_runtime;
