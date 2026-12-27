-- +goose Up
SET LOCAL check_function_bodies = off;
-- +goose StatementBegin
CREATE FUNCTION inventory.adjust_measured_stock_lot(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, target_stock uuid, target_lot uuid, expected integer, units integer, reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS(
  SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
  WHERE i.store_id=target_store AND i.id=target_offer AND v.kind=$4) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.adjust_stock_lot_legacy(subject,target_store,target_offer,request_key,target_stock,target_lot,expected,units,reason);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.adjust_stock_lot(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, target_lot uuid, expected integer, units integer, reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.adjust_stock_lot_legacy(subject,target_store,target_offer,request_key,target_stock,target_lot,expected,units,reason);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.adjust_stock_lot_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, target_lot uuid, expected integer, units integer, reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; s inventory.stock%ROWTYPE; b inventory.stock_lot_balances%ROWTYPE;
 prior inventory.stock_lot_adjustments%ROWTYPE; l inventory.stock_lots%ROWTYPE; root uuid; result jsonb;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000' OR target_stock IS NULL OR target_lot IS NULL OR
 expected IS NULL OR units IS NULL OR units<1 OR expected<units OR reason IS NULL OR
 reason NOT IN ('expired','damaged','count_difference') THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.lot-adjustment:'||request_key::text,0));
 SELECT stock_id INTO root FROM catalog.store_items WHERE store_id=target_store AND id=target_offer;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO s FROM inventory.stock WHERE id=target_stock AND (id=root OR parent_stock_id=root) FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO prior FROM inventory.stock_lot_adjustments WHERE request_id=request_key;
 IF FOUND THEN
  IF (prior.actor_id,prior.stock_id,prior.lot_id,prior.expected_quantity,prior.quantity,prior.reason)
   =(actor,target_stock,target_lot,expected,units,reason) AND (prior.result->>'storeId')::bigint=target_store
   AND (prior.result->>'itemId')::bigint=target_offer THEN RETURN prior.result; END IF;
  RETURN '409'::jsonb;
 END IF;
 SELECT * INTO l FROM inventory.stock_lots WHERE id=target_lot AND root_stock_id=root;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO b FROM inventory.stock_lot_balances WHERE stock_id=target_stock AND lot_id=target_lot FOR UPDATE;
 IF NOT FOUND OR b.quantity<>expected OR s.available_qty<units OR s.unit<>l.unit OR
  (reason='expired' AND (l.expires_on IS NULL OR l.expires_on>=timezone('Asia/Aden',clock_timestamp())::date)) OR
  EXISTS(SELECT FROM catalog.store_items WHERE stock_id=root AND revision=9223372036854775807)
 THEN RETURN '409'::jsonb; END IF;
 UPDATE inventory.stock_lot_balances SET quantity=quantity-units WHERE stock_id=target_stock AND lot_id=target_lot;
 UPDATE inventory.stock SET available_qty=s.available_qty-units WHERE id=target_stock;
 INSERT INTO inventory.movements(stock_id,kind,origin,previous_unit,unit,available_before,available_after)
 VALUES(target_stock,'recount','native',s.unit,s.unit,s.available_qty,s.available_qty-units);
 PERFORM catalog.bump_stock_offer_revisions(root);
 result:=jsonb_build_object('requestId',request_key,'storeId',target_store,'itemId',target_offer,'stockId',target_stock,'lotId',target_lot,
  'quantity',units,'remaining',expected-units,'reason',reason);
 INSERT INTO inventory.stock_lot_adjustments VALUES(request_key,actor,target_stock,target_lot,expected,units,reason,result,clock_timestamp());
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.allocate_reservation_lots() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE original integer; lots jsonb;
BEGIN
 IF TG_OP='INSERT' THEN
  IF NEW.state<>'held' THEN RETURN NEW; END IF;
  SELECT available_qty INTO STRICT original FROM inventory.stock WHERE id=NEW.stock_id;
  lots:=inventory.take_stock_lots(NEW.stock_id,NEW.quantity,original,false);
  INSERT INTO inventory.reservation_lot_allocations VALUES(NEW.order_id,NEW.stock_id,lots);
 ELSIF OLD.state='held' AND NEW.state='released' THEN
  SELECT a.lots INTO lots FROM inventory.reservation_lot_allocations a
   WHERE a.order_id=NEW.order_id AND a.stock_id=NEW.stock_id;
  IF FOUND THEN PERFORM inventory.put_stock_lots(NEW.stock_id,lots); END IF;
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.approve_measured_stock_count(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, target_stock uuid, branch uuid, lot uuid, lot_count boolean, expected bigint, physical integer, reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS(
  SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
  WHERE i.store_id=target_store AND i.id=target_offer AND v.kind=$4) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.approve_stock_count_legacy(subject,target_store,target_offer,request_key,target_stock,branch,lot,lot_count,expected,physical,reason);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.approve_stock_count(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, lot uuid, lot_count boolean, expected bigint, physical integer, reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.approve_stock_count_legacy(subject,target_store,target_offer,request_key,target_stock,branch,lot,lot_count,expected,physical,reason);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.approve_stock_count_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, lot uuid, lot_count boolean, expected bigint, physical integer, reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; prior inventory.count_approvals%ROWTYPE; command jsonb; result jsonb; held bigint; difference bigint;
 stock_row inventory.stock%ROWTYPE;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR
  target_stock IS NULL OR lot_count IS NULL OR (lot_count AND branch IS NOT NULL) OR
  (NOT lot_count AND lot IS NOT NULL) OR expected IS NULL OR expected<1 OR physical IS NULL OR physical<0 OR
  (reason IS NOT NULL AND (length(reason) NOT BETWEEN 1 AND 240 OR reason<>btrim(reason) OR reason ~ '[[:cntrl:]]'))
 THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.count-approval:'||request_key::text,0));
 command:=jsonb_build_object('store',target_store,'offer',target_offer,'stock',target_stock,'branch',branch,
  'lot',lot,'lotCount',lot_count,'expected',expected,'physical',physical,'reason',reason);
 SELECT * INTO prior FROM inventory.count_approvals WHERE request_id=request_key;
 IF FOUND THEN
  IF prior.actor_id=actor AND prior.command=command THEN RETURN prior.receipt; END IF;
  RETURN '409'::jsonb;
 END IF;
 -- Old clients may recover a committed receipt. They cannot create a new count.
 IF reason IS NULL THEN
  IF lot_count AND EXISTS(SELECT FROM inventory.lot_counts WHERE request_id=request_key) THEN
   RETURN inventory.count_stock_lot(subject,target_store,target_offer,request_key,target_stock,lot,expected,physical);
  ELSIF NOT lot_count AND branch IS NULL AND EXISTS(SELECT FROM inventory.central_counts WHERE request_id=request_key) THEN
   RETURN inventory.count_central_stock(subject,target_store,target_offer,request_key,target_stock,expected,physical);
  ELSIF NOT lot_count AND branch IS NOT NULL AND EXISTS(SELECT FROM inventory.branch_counts WHERE request_id=request_key) THEN
   RETURN inventory.count_branch_stock(subject,target_store,target_offer,request_key,target_stock,branch,expected,physical);
  END IF;
  RETURN '400'::jsonb;
 END IF;
 IF EXISTS(SELECT FROM inventory.central_counts WHERE request_id=request_key)
  OR EXISTS(SELECT FROM inventory.branch_counts WHERE request_id=request_key)
  OR EXISTS(SELECT FROM inventory.lot_counts WHERE request_id=request_key) THEN RETURN '409'::jsonb; END IF;
 IF lot_count THEN
  result:=inventory.count_stock_lot(subject,target_store,target_offer,request_key,target_stock,lot,expected,physical);
 ELSIF branch IS NULL THEN
  result:=inventory.count_central_stock(subject,target_store,target_offer,request_key,target_stock,expected,physical);
 ELSE
  result:=inventory.count_branch_stock(subject,target_store,target_offer,request_key,target_stock,branch,expected,physical);
 END IF;
 IF jsonb_typeof(result)<>'object' THEN RETURN result; END IF;
 held:=coalesce((result->>'heldQty')::bigint,(result->>'held')::bigint);
 difference:=physical::bigint-((result->>'availableBefore')::bigint+held);
 -- A matching count still establishes a new reviewed basis. The aggregate
 -- writers omit a movement when the quantity is unchanged; fence that basis.
 IF NOT lot_count AND difference=0 THEN
  SELECT * INTO STRICT stock_row FROM inventory.stock WHERE id=target_stock;
  INSERT INTO inventory.movements(stock_id,kind,origin,previous_unit,unit,available_before,available_after)
   VALUES(stock_row.id,'recount','native',stock_row.unit,stock_row.unit,stock_row.available_qty,stock_row.available_qty);
  PERFORM catalog.bump_stock_offer_revisions(stock_row.catalog_stock_id);
 END IF;
 result:=result||jsonb_build_object('reason',reason,'differenceQty',difference::text,'approvedBy',actor::text);
 INSERT INTO inventory.count_approvals(request_id,actor_id,command,receipt) VALUES(request_key,actor,command,result);
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.assemble_bundle(subject uuid, target_store bigint, request_key uuid, recipe uuid, output_item bigint, bundles integer) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT inventory.assemble_bundle_with_lot(subject,target_store,request_key,recipe,output_item,bundles,NULL);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.assemble_bundle_at_location(subject uuid, target_store bigint, request_key uuid, recipe uuid, output_item bigint, bundles integer, output_code text, branch uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,output_item) OR EXISTS(SELECT FROM catalog.bundle_recipe_components c WHERE c.recipe_id=recipe AND inventory.is_variable_offer(target_store,c.item_id)) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.assemble_bundle_at_location_legacy(subject,target_store,request_key,recipe,output_item,bundles,output_code,branch);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.assemble_bundle_at_location_legacy(subject uuid, target_store bigint, request_key uuid, recipe uuid, output_item bigint, bundles integer, output_code text, branch uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.assemble_bundle_with_lot(subject uuid, target_store bigint, request_key uuid, recipe uuid, output_item bigint, bundles integer, output_code text) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT inventory.assemble_bundle_at_location(subject,target_store,request_key,recipe,output_item,bundles,output_code,NULL);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.cancel_measured_purchase(subject uuid, target_store bigint, target_offer bigint, kind text, order_key uuid, request_key uuid, target_stock uuid, units integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT
  inventory.measured_purchase_matches(target_store,target_offer,kind,order_key,target_stock)
 THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.cancel_purchase_order_legacy(subject,target_store,target_offer,order_key,request_key,target_stock,units);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.cancel_purchase_order(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, expected_units integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.cancel_purchase_order_legacy(subject,target_store,target_offer,order_key,request_key,target_stock,expected_units);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.cancel_purchase_order_legacy(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, expected_units integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; p inventory.purchase_orders%ROWTYPE; c inventory.purchase_order_cancellations%ROWTYPE; received bigint;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF expected_units IS NULL OR expected_units<1 OR request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO p FROM inventory.purchase_orders WHERE id=order_key AND store_id=target_store
  AND offer_id=target_offer AND stock_id=target_stock FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.purchase-cancel:'||request_key::text,0));
 SELECT * INTO c FROM inventory.purchase_order_cancellations WHERE request_id=request_key;
 IF FOUND THEN
  IF c.order_id<>order_key OR c.quantity<>expected_units OR (c.actor_id IS NOT NULL AND c.actor_id<>actor) THEN RETURN '409'::jsonb; END IF;
 ELSE
  IF EXISTS(SELECT FROM inventory.purchase_order_cancellations WHERE order_id=order_key) THEN RETURN '409'::jsonb; END IF;
  SELECT coalesce(sum(r.quantity),0) INTO received FROM inventory.purchase_order_receipts l
   JOIN inventory.stock_receipts r ON r.request_id=l.receipt_id WHERE l.order_id=order_key;
  IF p.quantity-received<>expected_units THEN RETURN '409'::jsonb; END IF;
  INSERT INTO inventory.purchase_order_cancellations(request_id,order_id,quantity,actor_id)
  VALUES(request_key,order_key,p.quantity-received,actor) RETURNING * INTO c;
 END IF;
 RETURN jsonb_build_object('requestId',c.request_id,'orderId',c.order_id,'stockId',p.stock_id,
  'cancelled',c.quantity,'recordedAt',c.recorded_at);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.capture_purchase_kind() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 SELECT v.kind INTO NEW.measured_kind FROM inventory.variable_sale_units v WHERE v.stock_id=NEW.stock_id;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.capture_purchase_unit_epoch() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 PERFORM 1 FROM inventory.stock WHERE id=NEW.stock_id FOR SHARE;
 SELECT coalesce(max(id),0) INTO NEW.stock_unit_epoch FROM inventory.movements
  WHERE stock_id=NEW.stock_id AND kind='unit_recount';
 RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.check_lot_recount() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE tracked bigint;
BEGIN
 IF NEW.kind NOT IN ('recount','unit_recount') THEN RETURN NEW; END IF;
 SELECT coalesce(sum(quantity::bigint),0) INTO tracked FROM inventory.stock_lot_balances WHERE stock_id=NEW.stock_id;
 IF tracked>NEW.available_after OR (NEW.kind='unit_recount' AND tracked>0) THEN
  RAISE EXCEPTION 'reconcile recorded lots before changing this stock' USING ERRCODE='40001';
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.count_branch_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, expected_movement bigint, physical integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.count_branch_stock_legacy(subject,target_store,target_offer,request_key,target_stock,branch,expected_movement,physical);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.count_branch_stock_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, expected_movement bigint, physical integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; parent uuid; s inventory.stock%ROWTYPE; prior inventory.branch_counts%ROWTYPE;
 latest bigint; held numeric; remaining numeric; receipt jsonb;
BEGIN
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR
  target_stock IS NULL OR branch IS NULL OR expected_movement IS NULL OR expected_movement<1 OR physical IS NULL OR physical<0
 THEN RETURN '400'::jsonb; END IF;
 SELECT m.person_id INTO actor FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE o.store_id=target_store AND l.provider_subject=subject FOR SHARE OF o,m,l,g;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.branch-count:'||request_key::text,0));
 -- Transfer locks the parent before the branch stock. Use the same order.
 SELECT stock.id INTO parent FROM inventory.stock stock JOIN catalog.store_items i ON i.stock_id=stock.id
 WHERE i.store_id=target_store AND i.id=target_offer AND stock.branch_id IS NULL FOR UPDATE OF stock;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO s FROM inventory.stock WHERE id=target_stock AND parent_stock_id=parent
  AND branch_store_id=target_store AND branch_id=branch FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO prior FROM inventory.branch_counts WHERE request_id=request_key;
 IF FOUND THEN
  IF (prior.actor_id,prior.store_id,prior.offer_id,prior.stock_id,prior.branch_id,prior.expected_movement,prior.physical_qty)
    =(actor,target_store,target_offer,target_stock,branch,expected_movement,physical)
  THEN RETURN prior.receipt; END IF;
  RETURN '409'::jsonb;
 END IF;
 IF inventory.has_counted_lots(s.id) OR inventory.stock_in_delivery_custody(s.id) THEN RETURN '409'::jsonb; END IF;
 SELECT max(id) INTO latest FROM inventory.movements WHERE stock_id=s.id;
 IF latest IS DISTINCT FROM expected_movement THEN RETURN '409'::jsonb; END IF;
 SELECT coalesce(sum(quantity::numeric),0) INTO held FROM inventory.reservations WHERE stock_id=s.id AND state='held';
 remaining:=physical-held;
 IF remaining NOT BETWEEN 0 AND 2147483647 OR EXISTS(
  SELECT FROM catalog.store_items WHERE stock_id=parent AND revision=9223372036854775807)
 THEN RETURN '409'::jsonb; END IF;
 PERFORM inventory.recount_available(s.id,s.unit,remaining::integer);
 IF remaining<>s.available_qty THEN PERFORM catalog.bump_stock_offer_revisions(parent); END IF;
 receipt:=jsonb_build_object('requestId',request_key,'storeId',target_store,'itemId',target_offer,
  'stockId',s.id,'branchId',branch,'expectedMovement',expected_movement::text,'unit',s.unit,'physicalQty',physical,
  'heldQty',held::integer,'availableBefore',s.available_qty,'availableAfter',remaining::integer);
 INSERT INTO inventory.branch_counts(request_id,actor_id,store_id,offer_id,stock_id,branch_id,expected_movement,physical_qty,receipt)
 VALUES(request_key,actor,target_store,target_offer,s.id,branch,expected_movement,physical,receipt);
 RETURN receipt;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.count_central_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, expected_movement bigint, physical integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.count_central_stock_legacy(subject,target_store,target_offer,request_key,target_stock,expected_movement,physical);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.count_central_stock_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, expected_movement bigint, physical integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; s inventory.stock%ROWTYPE; prior inventory.central_counts%ROWTYPE;
 latest bigint; held numeric; remaining numeric; receipt jsonb;
BEGIN
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR
  target_stock IS NULL OR expected_movement IS NULL OR expected_movement<1 OR physical IS NULL OR physical<0
 THEN RETURN '400'::jsonb; END IF;
 SELECT m.person_id INTO actor FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE o.store_id=target_store AND l.provider_subject=subject FOR SHARE OF o,m,l,g;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.central-count:'||request_key::text,0));
 SELECT stock.* INTO s FROM inventory.stock stock JOIN catalog.store_items i ON i.stock_id=stock.id
 WHERE i.store_id=target_store AND i.id=target_offer AND stock.id=target_stock AND stock.branch_id IS NULL
 FOR UPDATE OF stock;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO prior FROM inventory.central_counts WHERE request_id=request_key;
 IF FOUND THEN
  IF (prior.actor_id,prior.store_id,prior.offer_id,prior.stock_id,prior.expected_movement,prior.physical_qty)
    =(actor,target_store,target_offer,target_stock,expected_movement,physical)
  THEN RETURN prior.receipt; END IF;
  RETURN '409'::jsonb;
 END IF;
 IF inventory.has_counted_lots(s.id) OR inventory.stock_in_delivery_custody(s.id) THEN RETURN '409'::jsonb; END IF;
 SELECT max(id) INTO latest FROM inventory.movements WHERE stock_id=s.id;
 IF latest IS DISTINCT FROM expected_movement THEN RETURN '409'::jsonb; END IF;
 SELECT coalesce(sum(quantity::numeric),0) INTO held FROM inventory.reservations WHERE stock_id=s.id AND state='held';
 remaining:=physical-held;
 IF remaining NOT BETWEEN 0 AND 2147483647 OR EXISTS(
  SELECT FROM catalog.store_items WHERE stock_id=s.id AND revision=9223372036854775807)
 THEN RETURN '409'::jsonb; END IF;
 PERFORM inventory.recount_available(s.id,s.unit,remaining::integer);
 IF remaining<>s.available_qty THEN PERFORM catalog.bump_stock_offer_revisions(s.id); END IF;
 receipt:=jsonb_build_object('requestId',request_key,'storeId',target_store,'itemId',target_offer,
  'stockId',s.id,'expectedMovement',expected_movement::text,'unit',s.unit,'physicalQty',physical,
  'heldQty',held::integer,'availableBefore',s.available_qty,'availableAfter',remaining::integer);
 INSERT INTO inventory.central_counts(request_id,actor_id,store_id,offer_id,stock_id,expected_movement,physical_qty,receipt)
 VALUES(request_key,actor,target_store,target_offer,s.id,expected_movement,physical,receipt);
 RETURN receipt;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.count_lot_quantities(stock uuid, lot uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE s inventory.stock%ROWTYPE; tracked bigint; held_total bigint; held_tracked bigint;
 selected_held bigint; selected_available bigint; invalid boolean;
BEGIN
 SELECT x.* INTO STRICT s FROM inventory.stock x WHERE x.id=count_lot_quantities.stock;
 SELECT coalesce(sum(quantity::bigint),0) INTO tracked FROM inventory.stock_lot_balances WHERE stock_id=stock;
 SELECT coalesce(sum(quantity::bigint),0) INTO held_total FROM inventory.reservations WHERE stock_id=stock AND state='held';
 SELECT coalesce(sum((e->>'quantity')::bigint),0),
  coalesce(sum((e->>'quantity')::bigint) FILTER(WHERE (e->>'lotId')::uuid=lot),0)
 INTO held_tracked,selected_held
 FROM inventory.reservations r JOIN inventory.reservation_lot_allocations a USING(order_id,stock_id)
 CROSS JOIN LATERAL jsonb_array_elements(a.lots) e WHERE r.stock_id=stock AND r.state='held';
 SELECT EXISTS(
  SELECT FROM inventory.reservations r JOIN inventory.reservation_lot_allocations a USING(order_id,stock_id)
  WHERE r.stock_id=stock AND r.state='held' AND
   ((SELECT coalesce(sum((e->>'quantity')::bigint),0) FROM jsonb_array_elements(a.lots) e)>r.quantity OR
    EXISTS(SELECT FROM jsonb_array_elements(a.lots) e LEFT JOIN inventory.stock_lots l ON l.id=(e->>'lotId')::uuid
     WHERE l.id IS NULL OR l.root_stock_id<>s.catalog_stock_id OR l.unit<>s.unit OR (e->>'quantity')::bigint<1))
 ) INTO invalid;
 IF tracked>s.available_qty OR held_tracked>held_total OR invalid THEN
  RAISE EXCEPTION 'Inconsistent stock lot allocations' USING ERRCODE='40001';
 END IF;
 IF lot IS NULL THEN selected_available:=s.available_qty-tracked; selected_held:=held_total-held_tracked;
 ELSE
  SELECT coalesce((SELECT quantity FROM inventory.stock_lot_balances WHERE stock_id=stock AND lot_id=lot),0)
   INTO selected_available;
 END IF;
 RETURN jsonb_build_object('available',selected_available,'held',selected_held::text);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.count_measured_branch_stock(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, target_stock uuid, branch uuid, expected_movement bigint, physical integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
BEGIN
 IF NOT EXISTS(SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
   WHERE i.store_id=target_store AND i.id=target_offer AND v.kind=$4) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.count_branch_stock_legacy(subject,target_store,target_offer,request_key,target_stock,branch,expected_movement,physical);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.count_measured_central_stock(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, target_stock uuid, expected_movement bigint, physical integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
BEGIN
 IF NOT EXISTS(SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
   WHERE i.store_id=target_store AND i.id=target_offer AND v.kind=$4) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.count_central_stock_legacy(subject,target_store,target_offer,request_key,target_stock,expected_movement,physical);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.count_stock_lot(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, lot uuid, expected bigint, physical integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; root uuid; s inventory.stock%ROWTYPE; prior inventory.lot_counts%ROWTYPE;
 basis jsonb; available bigint; held bigint; next_available bigint; total bigint; latest bigint; receipt jsonb;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR
  target_stock IS NULL OR expected IS NULL OR expected<1 OR physical IS NULL OR physical<0 OR
  lot='00000000-0000-0000-0000-000000000000'::uuid THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.lot-count:'||request_key::text,0));
 SELECT stock_id INTO root FROM catalog.store_items WHERE store_id=target_store AND id=target_offer;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM inventory.stock WHERE id=root FOR UPDATE;
 SELECT * INTO s FROM inventory.stock WHERE id=target_stock AND (id=root OR parent_stock_id=root) FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO prior FROM inventory.lot_counts WHERE request_id=request_key;
 IF FOUND THEN
  IF (prior.actor_id,prior.store_id,prior.offer_id,prior.stock_id,prior.lot_id,prior.expected_movement,prior.physical_qty)
    IS NOT DISTINCT FROM (actor,target_store,target_offer,target_stock,lot,expected,physical)
  THEN RETURN prior.receipt; END IF;
  RETURN '409'::jsonb;
 END IF;
 IF lot IS NOT NULL AND NOT EXISTS(SELECT FROM inventory.stock_lots l JOIN inventory.stock_lot_balances b ON b.lot_id=l.id
  WHERE l.id=lot AND l.root_stock_id=root AND l.unit=s.unit AND b.stock_id=s.id) THEN RETURN '404'::jsonb; END IF;
 SELECT max(id) INTO latest FROM inventory.movements WHERE stock_id=s.id;
 IF latest IS DISTINCT FROM expected OR inventory.stock_in_delivery_custody(s.id) OR
  EXISTS(SELECT FROM catalog.store_items WHERE stock_id=root AND revision=9223372036854775807)
 THEN RETURN '409'::jsonb; END IF;
 basis:=inventory.count_lot_quantities(s.id,lot);
 available:=(basis->>'available')::bigint; held:=(basis->>'held')::bigint;
 next_available:=physical::bigint-held; total:=s.available_qty::bigint+next_available-available;
 IF next_available NOT BETWEEN 0 AND 2147483647 OR total NOT BETWEEN 0 AND 2147483647 THEN RETURN '409'::jsonb; END IF;
 IF lot IS NOT NULL THEN
  UPDATE inventory.stock_lot_balances SET quantity=next_available WHERE stock_id=s.id AND lot_id=lot;
 END IF;
 UPDATE inventory.stock SET available_qty=total WHERE id=s.id;
 -- A movement also fences an unchanged total or an unchanged count.
 INSERT INTO inventory.movements(stock_id,kind,origin,previous_unit,unit,available_before,available_after)
 VALUES(s.id,'recount','native',s.unit,s.unit,s.available_qty,total);
 PERFORM catalog.bump_stock_offer_revisions(root);
 receipt:=jsonb_build_object('requestId',request_key,'storeId',target_store,'itemId',target_offer,'stockId',s.id,
  'lotId',lot,'expectedMovement',expected::text,'physicalQty',physical,'held',held,'availableBefore',available,
  'availableAfter',next_available,'unit',s.unit);
 INSERT INTO inventory.lot_counts VALUES(request_key,actor,target_store,target_offer,s.id,lot,expected,physical,receipt,clock_timestamp());
 RETURN receipt;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.create_measured_purchase(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, supplier uuid, supplier_name text, units integer, expected_stock uuid, expected_epoch bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; prior inventory.purchase_orders%ROWTYPE; s inventory.suppliers%ROWTYPE;
 root uuid; epoch bigint; result jsonb;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF kind IS NULL OR kind NOT IN ('mass','volume','length') OR expected_stock IS NULL OR
  expected_epoch IS NULL OR expected_epoch<0 OR supplier IS NULL OR units IS NULL OR units<1 OR
  request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR
  supplier_name IS NULL OR char_length(supplier_name) NOT BETWEEN 1 AND 120 OR
  supplier_name<>btrim(supplier_name) OR supplier_name ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.purchase:'||request_key::text,0));
 SELECT * INTO prior FROM inventory.purchase_orders WHERE request_id=request_key;
 IF FOUND THEN
  IF (prior.actor_id,prior.store_id,prior.offer_id,prior.stock_id,prior.stock_unit_epoch,
      prior.measured_kind,prior.supplier_id,prior.supplier,prior.quantity)
   IS DISTINCT FROM (actor,target_store,target_offer,expected_stock,expected_epoch,kind,supplier,supplier_name,units)
  THEN RETURN '409'::jsonb; END IF;
  RETURN jsonb_build_object('id',prior.id,'requestId',prior.request_id,'storeId',prior.store_id,
   'itemId',prior.offer_id,'stockId',prior.stock_id,'supplier',prior.supplier,
   'quantity',prior.quantity,'unit',prior.unit,'supplierId',prior.supplier_id);
 END IF;
 SELECT i.stock_id INTO root FROM catalog.store_items i
  JOIN inventory.stock st ON st.id=i.stock_id AND st.parent_stock_id IS NULL
  JOIN inventory.variable_sale_units v ON v.stock_id=st.id AND v.kind=create_measured_purchase.kind
  WHERE i.store_id=target_store AND i.id=target_offer FOR SHARE OF st;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT coalesce(max(m.id),0) INTO epoch FROM inventory.movements m WHERE m.stock_id=root AND m.kind='unit_recount';
 IF (root,epoch) IS DISTINCT FROM (expected_stock,expected_epoch) THEN RETURN '409'::jsonb; END IF;
 SELECT * INTO s FROM inventory.suppliers WHERE id=supplier AND store_id=target_store FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF NOT s.active OR s.name IS DISTINCT FROM supplier_name THEN RETURN '409'::jsonb; END IF;
 result:=inventory.create_purchase_order_legacy(subject,target_store,target_offer,request_key,supplier_name,units);
 IF jsonb_typeof(result) IS DISTINCT FROM 'object' THEN RETURN result; END IF;
 UPDATE inventory.purchase_orders p SET supplier_id=create_measured_purchase.supplier WHERE p.request_id=create_measured_purchase.request_key;
 RETURN result||jsonb_build_object('supplierId',supplier);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.create_purchase_batch(subject uuid, target_store bigint, request_key uuid, supplier uuid, lines jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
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
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.create_purchase_order(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier_name text, units integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.create_purchase_order_legacy(subject,target_store,target_offer,request_key,supplier_name,units);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.create_purchase_order_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier_name text, units integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; stock uuid; p inventory.purchase_orders%ROWTYPE; unit_name text;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR units IS NULL OR units<1 OR
 supplier_name IS NULL OR char_length(supplier_name) NOT BETWEEN 1 AND 120 OR supplier_name<>btrim(supplier_name) OR supplier_name ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.purchase:'||request_key::text,0));
 SELECT i.stock_id,s.unit INTO stock,unit_name FROM catalog.store_items i JOIN inventory.stock s ON s.id=i.stock_id
 WHERE i.id=target_offer AND i.store_id=target_store AND s.branch_id IS NULL FOR SHARE OF s;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO p FROM inventory.purchase_orders WHERE request_id=request_key;
 IF FOUND THEN
  IF p.supplier_id IS NOT NULL THEN RETURN '409'::jsonb; END IF;
  IF (p.actor_id,p.store_id,p.offer_id,p.stock_id,p.supplier,p.quantity)
   IS DISTINCT FROM (actor,target_store,target_offer,stock,supplier_name,units) THEN RETURN '409'::jsonb; END IF;
 ELSE
  INSERT INTO inventory.purchase_orders(request_id,actor_id,store_id,offer_id,stock_id,supplier,unit,quantity)
  VALUES(request_key,actor,target_store,target_offer,stock,supplier_name,unit_name,units) RETURNING * INTO p;
 END IF;
 RETURN jsonb_build_object('id',p.id,'requestId',p.request_id,'storeId',p.store_id,'itemId',p.offer_id,
 'stockId',p.stock_id,'supplier',p.supplier,'quantity',p.quantity,'unit',p.unit);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.create_reviewed_purchase(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier uuid, supplier_name text, units integer, expected_stock uuid, expected_epoch bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.create_reviewed_purchase_legacy(subject,target_store,target_offer,request_key,supplier,supplier_name,units,expected_stock,expected_epoch);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.create_reviewed_purchase_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier uuid, supplier_name text, units integer, expected_stock uuid, expected_epoch bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; prior inventory.purchase_orders%ROWTYPE; stock uuid; epoch bigint;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF expected_stock IS NULL OR expected_epoch IS NULL OR expected_epoch<0 OR supplier IS NULL OR
  request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
 THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.purchase:'||request_key::text,0));
 SELECT * INTO prior FROM inventory.purchase_orders WHERE request_id=request_key;
 IF FOUND THEN
  IF (prior.actor_id,prior.store_id,prior.offer_id,prior.stock_id,prior.stock_unit_epoch)
   IS DISTINCT FROM (actor,target_store,target_offer,expected_stock,expected_epoch) THEN RETURN '409'::jsonb; END IF;
 ELSE
  SELECT s.id INTO stock FROM catalog.store_items i JOIN inventory.stock s ON s.id=i.stock_id
   WHERE i.store_id=target_store AND i.id=target_offer AND s.parent_stock_id IS NULL FOR SHARE OF s;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT coalesce(max(id),0) INTO epoch FROM inventory.movements WHERE stock_id=stock AND kind='unit_recount';
  IF (stock,epoch) IS DISTINCT FROM (expected_stock,expected_epoch) THEN RETURN '409'::jsonb; END IF;
 END IF;
 RETURN inventory.create_supplier_purchase(subject,target_store,target_offer,request_key,supplier,supplier_name,units);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.create_supplier(subject uuid, target_store bigint, request_key uuid, supplier_name text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; s inventory.suppliers%ROWTYPE;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000' OR supplier_name IS NULL OR
 char_length(supplier_name) NOT BETWEEN 1 AND 120 OR supplier_name<>btrim(supplier_name) OR supplier_name ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.supplier:'||request_key::text,0));
 SELECT * INTO s FROM inventory.suppliers WHERE request_id=request_key;
 IF FOUND THEN
  IF (s.actor_id,s.store_id,s.name) IS DISTINCT FROM (actor,target_store,supplier_name) THEN RETURN '409'::jsonb; END IF;
  RETURN inventory.supplier_json(s);
 END IF;
 INSERT INTO inventory.suppliers(request_id,actor_id,store_id,name) VALUES(request_key,actor,target_store,supplier_name)
 RETURNING * INTO s;
 RETURN inventory.supplier_json(s);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.create_supplier_purchase(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier uuid, supplier_name text, units integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.create_supplier_purchase_legacy(subject,target_store,target_offer,request_key,supplier,supplier_name,units);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.create_supplier_purchase_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier uuid, supplier_name text, units integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; s inventory.suppliers%ROWTYPE; p inventory.purchase_orders%ROWTYPE; result jsonb;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.purchase:'||request_key::text,0));
 SELECT * INTO p FROM inventory.purchase_orders WHERE request_id=request_key;
 IF FOUND THEN
  IF (p.actor_id,p.store_id,p.offer_id,p.supplier_id,p.supplier,p.quantity)
   IS DISTINCT FROM (actor,target_store,target_offer,supplier,supplier_name,units) THEN RETURN '409'::jsonb; END IF;
  RETURN jsonb_build_object('id',p.id,'requestId',p.request_id,'storeId',p.store_id,'itemId',p.offer_id,
   'stockId',p.stock_id,'supplier',p.supplier,'quantity',p.quantity,'unit',p.unit,'supplierId',p.supplier_id);
 END IF;
 SELECT * INTO s FROM inventory.suppliers WHERE id=supplier AND store_id=target_store FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF NOT s.active OR s.name IS DISTINCT FROM supplier_name THEN RETURN '409'::jsonb; END IF;
 result:=inventory.create_purchase_order(subject,target_store,target_offer,request_key,supplier_name,units);
 IF jsonb_typeof(result)<>'object' THEN RETURN result; END IF;
 UPDATE inventory.purchase_orders SET supplier_id=create_supplier_purchase_legacy.supplier WHERE request_id=create_supplier_purchase_legacy.request_key;
 RETURN result||jsonb_build_object('supplierId',supplier);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.fence_changed_reservation_lots() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE s inventory.stock%ROWTYPE;
BEGIN
 IF NEW.lots IS DISTINCT FROM OLD.lots AND EXISTS(
  SELECT FROM inventory.reservations WHERE order_id=NEW.order_id AND stock_id=NEW.stock_id AND state='held'
 ) THEN
  SELECT * INTO STRICT s FROM inventory.stock WHERE id=NEW.stock_id FOR UPDATE;
  INSERT INTO inventory.movements(stock_id,kind,origin,previous_unit,unit,available_before,available_after)
  VALUES(s.id,'recount','native',s.unit,s.unit,s.available_qty,s.available_qty);
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.finish_reservation(target_order bigint, target_stock uuid, disposition text) RETURNS void
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE old_stock inventory.stock%ROWTYPE;
        held inventory.reservations%ROWTYPE;
        resulting integer;
BEGIN
    IF disposition NOT IN ('released','consumed') THEN RAISE EXCEPTION 'Invalid reservation disposition'; END IF;
    SELECT * INTO STRICT old_stock FROM inventory.stock WHERE id=target_stock FOR UPDATE;
    SELECT * INTO STRICT held FROM inventory.reservations
    WHERE order_id=target_order AND stock_id=target_stock FOR UPDATE;
    IF held.state<>'held' OR held.unit<>old_stock.unit
    THEN RAISE EXCEPTION 'Reservation cannot be resolved'; END IF;
    resulting:=old_stock.available_qty;
    IF disposition='released' THEN
        resulting:=resulting+held.quantity;
        UPDATE inventory.stock SET available_qty=resulting WHERE id=target_stock;
    END IF;
    UPDATE inventory.reservations SET state=disposition,resolved_at=now()
    WHERE order_id=target_order AND stock_id=target_stock;
    INSERT INTO inventory.movements
        (stock_id,order_id,kind,origin,previous_unit,unit,available_before,available_after,quantity)
    VALUES(target_stock,target_order,CASE WHEN disposition='released' THEN 'release' ELSE 'consume' END,
           'native',held.unit,held.unit,old_stock.available_qty,resulting,held.quantity);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.guard_expired_delivery_pickup() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF NEW.stage='picked_up' AND OLD.stage IS DISTINCT FROM NEW.stage
    AND inventory.has_expired_order_lots(NEW.order_id) THEN
  RAISE EXCEPTION 'Expired held lots require replacement before pickup' USING ERRCODE='P0421';
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.guard_fixed_pack_unit() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF NEW.unit IS DISTINCT FROM OLD.unit AND EXISTS
  (SELECT FROM inventory.fixed_sale_packs WHERE stock_id=OLD.id)
 THEN RAISE EXCEPTION 'Fixed sale pack unit cannot change' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.guard_variable_sale_unit() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF NEW.unit IS DISTINCT FROM OLD.unit AND EXISTS (
   SELECT FROM inventory.variable_sale_units WHERE stock_id=coalesce(OLD.parent_stock_id,OLD.id))
 THEN RAISE EXCEPTION 'Variable stock unit cannot change' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.has_counted_lots(stock uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT EXISTS(SELECT FROM inventory.stock_lot_balances WHERE stock_id=stock AND quantity>0)
 OR EXISTS(SELECT FROM inventory.reservations r JOIN inventory.reservation_lot_allocations a USING(order_id,stock_id)
  WHERE r.stock_id=stock AND r.state='held' AND jsonb_array_length(a.lots)>0);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.has_expired_order_lots(target_order bigint) RETURNS boolean
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT EXISTS (
  SELECT FROM inventory.reservations r
  JOIN inventory.reservation_lot_allocations a USING(order_id,stock_id)
  CROSS JOIN LATERAL jsonb_array_elements(a.lots) e
  JOIN inventory.stock_lots l ON l.id=(e->>'lotId')::uuid
  WHERE r.order_id=target_order AND r.state='held'
   AND l.expires_on<timezone('Asia/Aden',clock_timestamp())::date
 );
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.initialize_available(target_sku uuid, stock_unit text, quantity integer) RETURNS uuid
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE new_stock uuid;
BEGIN
    INSERT INTO inventory.stock (sku_id,unit,available_qty)
    VALUES (target_sku,stock_unit,quantity) RETURNING id INTO new_stock;
    INSERT INTO inventory.movements (stock_id,kind,origin,unit,available_after)
    VALUES (new_stock,'opening','native',stock_unit,quantity);
    RETURN new_stock;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.is_variable_offer(target_store bigint, target_item bigint) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT EXISTS(SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
   WHERE i.store_id=target_store AND i.id=target_item);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.lock_delivery_stock_for_count() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF NEW.stage='picked_up' AND OLD.stage IS DISTINCT FROM NEW.stage THEN
  PERFORM s.id FROM inventory.stock s WHERE s.id IN (
   SELECT x.catalog_stock_id FROM inventory.reservations r JOIN inventory.stock x ON x.id=r.stock_id
   WHERE r.order_id=NEW.order_id AND r.state='held'
  ) ORDER BY s.id FOR UPDATE;
  PERFORM s.id FROM inventory.stock s WHERE s.id IN (
   SELECT r.stock_id FROM inventory.reservations r WHERE r.order_id=NEW.order_id AND r.state='held'
  ) ORDER BY s.id FOR UPDATE;
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.measured_base_unit(kind text) RETURNS text
    LANGUAGE sql IMMUTABLE STRICT
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT CASE kind WHEN 'mass' THEN 'غ' WHEN 'volume' THEN 'مل' WHEN 'length' THEN 'مم' END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.measured_purchase_matches(target_store bigint, target_offer bigint, kind text, order_key uuid, target_stock uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
 SELECT EXISTS(SELECT FROM inventory.purchase_orders p
  JOIN inventory.variable_sale_units v ON v.stock_id=p.stock_id AND v.kind=p.measured_kind
  WHERE p.id=order_key AND p.store_id=target_store AND p.offer_id=target_offer
    AND p.stock_id=target_stock AND p.measured_kind=$3);
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.measured_purchase_page(subject uuid, target_store bigint, target_offer bigint, kind text, view_name text, order_key uuid, before_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS(
  SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
  WHERE i.store_id=target_store AND i.id=target_offer AND v.kind=measured_purchase_page.kind)
 THEN RETURN '404'::jsonb; END IF;
 CASE view_name
  WHEN 'orders' THEN RETURN inventory.purchase_order_history(subject,target_store,target_offer,before_id);
  WHEN 'lots' THEN RETURN inventory.purchase_lot_history(subject,target_store,target_offer,before_id);
  WHEN 'receipts' THEN
   IF NOT EXISTS(SELECT FROM inventory.purchase_orders p WHERE p.id=order_key AND p.store_id=target_store
     AND p.offer_id=target_offer AND p.measured_kind=measured_purchase_page.kind)
   THEN RETURN '404'::jsonb; END IF;
   RETURN inventory.purchase_receipt_history(subject,target_store,target_offer,order_key,before_id);
  WHEN 'rejections' THEN
   IF NOT EXISTS(SELECT FROM inventory.purchase_orders p WHERE p.id=order_key AND p.store_id=target_store
     AND p.offer_id=target_offer AND p.measured_kind=measured_purchase_page.kind)
   THEN RETURN '404'::jsonb; END IF;
   RETURN inventory.purchase_rejection_history(subject,target_store,target_offer,order_key,before_id);
  ELSE RETURN '400'::jsonb;
 END CASE;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.measured_stock_locations(subject uuid, target_store bigint, target_offer bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('storeId',o.store_id,'itemId',o.id,'stockId',s.id,'unit',s.unit,
      'kind',v.kind,'baseUnit',inventory.measured_base_unit(v.kind),'basisBase',v.basis_base,
      'availableQty',s.available_qty,'revision',o.revision::text,
      'branches',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',b.id,'name',b.name,'enabled',b.enabled,
            'availableQty',coalesce(bs.available_qty,0),
            'heldQty',(SELECT coalesce(sum(r.quantity::numeric),0)::text FROM inventory.reservations r
                       WHERE r.stock_id=bs.id AND r.state='held'),
            'countBasis',CASE WHEN bs.id IS NULL THEN NULL ELSE jsonb_build_object('stockId',bs.id,
              'expectedMovement',(SELECT max(m.id)::text FROM inventory.movements m WHERE m.stock_id=bs.id)) END)
          ORDER BY b.name,b.id),'[]'::jsonb)
          FROM merchants.store_branches b
          LEFT JOIN inventory.stock bs ON bs.parent_stock_id=s.id AND bs.branch_id=b.id
          WHERE b.store_id=o.store_id),
      'lastTransfer',(SELECT t.receipt FROM inventory.branch_transfers t WHERE t.stock_id=s.id
               ORDER BY t.sequence_id DESC LIMIT 1))
 FROM catalog.owner_items_all o JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
 JOIN inventory.stock s ON s.id=i.stock_id JOIN inventory.variable_sale_units v ON v.stock_id=s.id
 WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id=target_offer;
$$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION inventory.owner_bundle_availability(subject uuid, target_store bigint, items bigint[], units integer[]) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT inventory.owner_bundle_availability_at_location(subject,target_store,items,units,NULL);
$$;
-- +goose StatementEnd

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

-- +goose StatementBegin
CREATE FUNCTION inventory.owner_count_approval_history(subject uuid, target_store bigint, target_offer bigint, target_stock uuid, before_basis bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE root uuid; result jsonb;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF target_stock IS NULL OR (before_basis IS NOT NULL AND before_basis<1) THEN RETURN '400'::jsonb; END IF;
 SELECT stock_id INTO root FROM catalog.store_items WHERE store_id=target_store AND id=target_offer;
 IF NOT FOUND OR NOT EXISTS(SELECT FROM inventory.stock WHERE id=target_stock AND
  (id=root OR (parent_stock_id=root AND branch_store_id=target_store))) THEN RETURN '404'::jsonb; END IF;
 SELECT jsonb_build_object('storeId',target_store,'itemId',target_offer,'stockId',target_stock,
  'entries',coalesce(jsonb_agg(entry ORDER BY basis DESC) FILTER(WHERE n<=20),'[]'::jsonb),
  'next',CASE WHEN count(*)>20 THEN (array_agg(basis ORDER BY basis DESC))[20]::text ELSE NULL END)
 INTO result FROM (
  SELECT (a.command->>'expected')::bigint basis,
   row_number() OVER(ORDER BY (a.command->>'expected')::bigint DESC) n,
   jsonb_build_object('requestId',a.request_id,'expectedMovement',a.command->>'expected',
    'physicalQty',a.command->'physical',
    'expectedQty',((a.receipt->>'availableBefore')::bigint+
      coalesce((a.receipt->>'heldQty')::bigint,(a.receipt->>'held')::bigint))::text,
    'differenceQty',a.receipt->>'differenceQty','reason',a.receipt->>'reason',
    'approvedBy',a.receipt->>'approvedBy','unit',a.receipt->>'unit',
    'lotCount',a.command->'lotCount','lotId',a.command->'lot',
    'lotCode',(SELECT l.code FROM inventory.stock_lots l WHERE l.id=(a.command->>'lot')::uuid),
    'recordedAt',a.recorded_at) entry
  FROM inventory.count_approvals a WHERE a.command->>'stock'=target_stock::text
   AND a.command->>'store'=target_store::text
   AND (before_basis IS NULL OR (a.command->>'expected')::bigint<before_basis)
  ORDER BY (a.command->>'expected')::bigint DESC LIMIT 21
 ) page;
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.owner_lot_count_page(subject uuid, target_store bigint, target_offer bigint, target_stock uuid, after_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE root uuid; s inventory.stock%ROWTYPE; latest bigint; lots jsonb; next_id uuid; loose jsonb;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT stock_id INTO root FROM catalog.store_items WHERE store_id=target_store AND id=target_offer;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM inventory.stock WHERE id=root FOR SHARE;
 SELECT * INTO s FROM inventory.stock WHERE id=target_stock AND (id=root OR parent_stock_id=root) FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT max(id) INTO latest FROM inventory.movements WHERE stock_id=s.id;
 IF latest IS NULL THEN RETURN '409'::jsonb; END IF;
 loose:=inventory.count_lot_quantities(s.id,NULL);
 SELECT coalesce(jsonb_agg(jsonb_build_object('lotId',l.id,'code',l.code,'unit',l.unit,
  'expiresOn',to_char(l.expires_on,'YYYY-MM-DD'))||inventory.count_lot_quantities(s.id,l.id) ORDER BY l.id),'[]'::jsonb)
 INTO lots FROM (
  SELECT l.id FROM inventory.stock_lot_balances b JOIN inventory.stock_lots l ON l.id=b.lot_id
  WHERE b.stock_id=s.id AND l.root_stock_id=root AND l.unit=s.unit AND (after_id IS NULL OR l.id>after_id)
  ORDER BY l.id LIMIT 101
 ) page JOIN inventory.stock_lots l ON l.id=page.id;
 IF jsonb_array_length(lots)>100 THEN lots:=lots-100; next_id:=(lots->99->>'lotId')::uuid; END IF;
 RETURN jsonb_build_object('stockId',s.id,'expectedMovement',latest::text,'unit',s.unit,'branchId',s.branch_id,
  'blocked',inventory.stock_in_delivery_custody(s.id),'untracked',loose,'lots',lots,'next',next_id);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.owner_order_stock_review(subject uuid, target_store bigint, target_order bigint, after_id uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE lots jsonb; next_id uuid;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS (
  SELECT FROM commerce.orders o WHERE o.id=target_order AND o.store_id=target_store
 ) THEN RETURN '404'::jsonb; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('lotId',id,'code',code,'unit',unit,
  'expiresOn',to_char(expires_on,'YYYY-MM-DD'),'quantity',quantity) ORDER BY id),'[]'::jsonb)
 INTO lots FROM (
  SELECT l.id,l.code,l.unit,l.expires_on,sum((entry->>'quantity')::bigint) AS quantity FROM inventory.reservations r
  JOIN inventory.reservation_lot_allocations a ON a.order_id=r.order_id AND a.stock_id=r.stock_id
  CROSS JOIN LATERAL jsonb_array_elements(a.lots) entry
  JOIN inventory.stock_lots l ON l.id=(entry->>'lotId')::uuid
  WHERE r.order_id=target_order AND r.state='held'
    AND (entry->>'quantity')::integer>0
    AND l.expires_on<timezone('Asia/Aden',statement_timestamp())::date
    AND (after_id IS NULL OR l.id>after_id)
  GROUP BY l.id,l.code,l.unit,l.expires_on ORDER BY l.id LIMIT 101
 ) held;
 IF jsonb_array_length(lots)>100 THEN
  lots:=lots-100;
  next_id:=(lots->99->>'lotId')::uuid;
 END IF;
 RETURN jsonb_build_object('orderId',target_order,'lots',lots,'next',next_id);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.owner_shipment_expiry_review(subject uuid, target_store bigint, target_offer bigint, shipment uuid, after_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE lots jsonb; next_id uuid;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS(
  SELECT FROM inventory.stock_shipments s WHERE s.id=shipment AND s.store_id=target_store AND s.offer_id=target_offer
 ) THEN RETURN '404'::jsonb; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('lotId',id,'code',code,'unit',unit,
  'expiresOn',to_char(expires_on,'YYYY-MM-DD'),'quantity',quantity) ORDER BY id),'[]'::jsonb)
 INTO lots FROM (
  SELECT l.id,l.code,l.unit,l.expires_on,b.quantity FROM inventory.shipment_lot_balances b
  JOIN inventory.stock_lots l ON l.id=b.lot_id
  WHERE b.shipment_id=shipment AND b.quantity>0
   AND l.expires_on<timezone('Asia/Aden',statement_timestamp())::date
   AND (after_id IS NULL OR l.id>after_id)
  ORDER BY l.id LIMIT 101
 ) page;
 IF jsonb_array_length(lots)>100 THEN
  lots:=lots-100;
  next_id:=(lots->99->>'lotId')::uuid;
 END IF;
 RETURN jsonb_build_object('shipmentId',shipment,'lots',lots,'next',next_id);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.owner_shipment_lot_page(subject uuid, target_store bigint, target_offer bigint, shipment uuid, after_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE lots jsonb; next_id uuid; loose bigint;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS(
  SELECT FROM inventory.stock_shipments WHERE id=shipment AND store_id=target_store AND offer_id=target_offer
 ) THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM inventory.stock_shipments WHERE id=shipment FOR SHARE;
 SELECT p.quantity::bigint-p.received-p.returned-p.lost-coalesce((
  SELECT sum(b.quantity::bigint) FROM inventory.shipment_lot_balances b WHERE b.shipment_id=p.id),0)
 INTO loose FROM inventory.stock_shipments p WHERE p.id=shipment;
 IF loose<0 THEN RAISE EXCEPTION 'Inconsistent shipment lot balance'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('lotId',id,'code',code,'unit',unit,
  'expiresOn',to_char(expires_on,'YYYY-MM-DD'),'quantity',quantity) ORDER BY id),'[]'::jsonb)
 INTO lots FROM (
  SELECT l.id,l.code,l.unit,l.expires_on,b.quantity FROM inventory.shipment_lot_balances b
  JOIN inventory.stock_lots l ON l.id=b.lot_id WHERE b.shipment_id=shipment AND b.quantity>0
   AND (after_id IS NULL OR l.id>after_id) ORDER BY l.id LIMIT 101
 ) page;
 IF jsonb_array_length(lots)>100 THEN lots:=lots-100; next_id:=(lots->99->>'lotId')::uuid; END IF;
 RETURN jsonb_build_object('shipmentId',shipment,'lots',lots,'untracked',loose,'next',next_id);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.owner_stock_detail(subject uuid, target_store bigint, target_item bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
      'storeId',i.store_id,'itemId',i.id,'stockId',s.id,'skuId',s.sku_id,
      'unit',s.unit,'availableQty',s.available_qty,
      'heldQty',(SELECT coalesce(sum(r.quantity::numeric),0)::text FROM inventory.reservations r WHERE r.stock_id=s.id AND r.state='held'),
      'recentReservations',r.page->'reservations','moreReservations',r.page->'more',
      'recentMovements',m.page->'movements','moreMovements',m.page->'more')
    FROM catalog.owner_items o
    JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
    JOIN inventory.stock s ON s.id=i.stock_id
    CROSS JOIN LATERAL (SELECT inventory.stock_reservations_page(s.id,NULL,NULL) AS page) r
    CROSS JOIN LATERAL (SELECT inventory.stock_movements_page(s.id,NULL) AS page) m
    WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id=target_item
    LIMIT 1;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.owner_stock_locations(subject uuid, target_store bigint, target_offer bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object('storeId',o.store_id,'itemId',o.id,'stockId',s.id,'unit',s.unit,
      'availableQty',s.available_qty,'revision',o.revision::text,
      'branches',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',b.id,'name',b.name,'enabled',b.enabled,
            'availableQty',coalesce(bs.available_qty,0),
            'heldQty',(SELECT coalesce(sum(r.quantity::numeric),0)::text FROM inventory.reservations r
                       WHERE r.stock_id=bs.id AND r.state='held'),
            'countBasis',CASE WHEN bs.id IS NULL THEN NULL ELSE jsonb_build_object('stockId',bs.id,
              'expectedMovement',(SELECT max(m.id)::text FROM inventory.movements m WHERE m.stock_id=bs.id)) END)
          ORDER BY b.name,b.id),'[]'::jsonb)
          FROM merchants.store_branches b
          LEFT JOIN inventory.stock bs ON bs.parent_stock_id=s.id AND bs.branch_id=b.id
          WHERE b.store_id=o.store_id),
      'lastTransfer',(SELECT t.receipt FROM inventory.branch_transfers t WHERE t.stock_id=s.id
               ORDER BY t.sequence_id DESC LIMIT 1))
    FROM catalog.owner_items o JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
    JOIN inventory.stock s ON s.id=i.stock_id
    WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id=target_offer;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.owner_stock_lot_page(subject uuid, target_store bigint, target_offer bigint, before_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE root uuid;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT stock_id INTO root FROM catalog.store_items WHERE store_id=target_store AND id=target_offer;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF before_id IS NOT NULL AND NOT EXISTS(SELECT FROM inventory.stock_lot_balances b
  JOIN inventory.stock_lots l ON l.id=b.lot_id WHERE b.id=before_id AND l.root_stock_id=root)
 THEN RETURN '404'::jsonb; END IF;
 RETURN coalesce((SELECT jsonb_agg(jsonb_build_object('id',b.id,'lotId',l.id,'stockId',b.stock_id,
  'branchId',s.branch_id,'code',l.code,'expiresOn',to_char(l.expires_on,'YYYY-MM-DD'),
  'unit',l.unit,'quantity',b.quantity) ORDER BY b.id DESC)
  FROM (SELECT x.* FROM inventory.stock_lot_balances x JOIN inventory.stock_lots y ON y.id=x.lot_id
   WHERE y.root_stock_id=root AND x.quantity>0 AND (before_id IS NULL OR x.id<before_id)
   ORDER BY x.id DESC LIMIT 100) b
  JOIN inventory.stock_lots l ON l.id=b.lot_id JOIN inventory.stock s ON s.id=b.stock_id),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.owner_stock_movements(subject uuid, target_store bigint, target_item bigint, before_id bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object('storeId',o.store_id,'itemId',o.id,'stockId',i.stock_id)
      || inventory.stock_movements_page(i.stock_id,before_id)
    FROM catalog.owner_items o
    JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
    JOIN inventory.movements cursor_row ON cursor_row.id=before_id AND cursor_row.stock_id=i.stock_id
    WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id=target_item
    LIMIT 1;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.owner_stock_reservations(subject uuid, target_store bigint, target_item bigint, before_order bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object('storeId',i.store_id,'itemId',i.id,'stockId',i.stock_id)
      || inventory.stock_reservations_page(i.stock_id,anchor.recorded_at,anchor.order_id)
    FROM catalog.owner_items o
    JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
    JOIN inventory.reservations anchor ON anchor.stock_id=i.stock_id AND anchor.order_id=before_order
    WHERE o.provider_subject=subject AND i.store_id=target_store AND i.id=target_item
    LIMIT 1;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.preserve_purchase_identity() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF (NEW.id,NEW.request_id,NEW.actor_id,NEW.store_id,NEW.offer_id,NEW.stock_id,NEW.unit,
     NEW.quantity,NEW.supplier,NEW.stock_unit_epoch,NEW.measured_kind)
 IS DISTINCT FROM
    (OLD.id,OLD.request_id,OLD.actor_id,OLD.store_id,OLD.offer_id,OLD.stock_id,OLD.unit,
     OLD.quantity,OLD.supplier,OLD.stock_unit_epoch,OLD.measured_kind)
 THEN RAISE EXCEPTION 'immutable purchase identity' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.protect_shipment_unit() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF NEW.unit IS DISTINCT FROM OLD.unit AND EXISTS(SELECT FROM inventory.stock_shipments
  WHERE stock_id=OLD.id AND received::bigint+returned+lost<quantity) THEN
  RAISE EXCEPTION 'stock has outstanding shipments' USING ERRCODE='40001';
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_actor(subject uuid, target_store bigint) RETURNS bigint
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT m.person_id FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE o.store_id=target_store AND l.provider_subject=subject FOR SHARE OF o,m,l,g
$$;
-- +goose StatementEnd

CREATE TABLE inventory.purchase_batches (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    request_id uuid NOT NULL,
    actor_id bigint NOT NULL,
    store_id bigint NOT NULL,
    supplier_id uuid NOT NULL,
    supplier_name text NOT NULL,
    lines_input jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL
);

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_batch_json(b inventory.purchase_batches, progress boolean) RETURNS jsonb
    LANGUAGE sql
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('id',b.id,'requestId',b.request_id,'storeId',b.store_id,
 'supplierId',b.supplier_id,'supplier',b.supplier_name,'lines',coalesce((
  SELECT jsonb_agg(jsonb_build_object('orderId',p.id,'itemId',p.offer_id,'stockId',p.stock_id,
   'quantity',p.quantity,'unit',p.unit,'received',CASE WHEN progress THEN coalesce((
    SELECT sum(r.quantity) FROM inventory.purchase_order_receipts l
    JOIN inventory.stock_receipts r ON r.request_id=l.receipt_id WHERE l.order_id=p.id),0) ELSE 0 END,
   'cancelled',CASE WHEN progress THEN coalesce((SELECT c.quantity FROM inventory.purchase_order_cancellations c WHERE c.order_id=p.id),0) ELSE 0 END)
   ORDER BY p.offer_id)
  FROM inventory.purchase_batch_lines l JOIN inventory.purchase_orders p ON p.id=l.order_id WHERE l.batch_id=b.id
 ),'[]'::jsonb));
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_batch_page(subject uuid, target_store bigint, before_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_lot_history(subject uuid, target_store bigint, target_offer bigint, before_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE boundary inventory.stock_receipts%ROWTYPE;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS
  (SELECT FROM catalog.store_items WHERE id=target_offer AND store_id=target_store) THEN RETURN '404'::jsonb; END IF;
 IF before_id IS NOT NULL THEN
  SELECT * INTO boundary FROM inventory.stock_receipts WHERE request_id=before_id AND store_id=target_store AND offer_id=target_offer;
  IF NOT FOUND OR NOT EXISTS(SELECT FROM inventory.purchase_receipt_lots WHERE receipt_id=before_id) THEN RETURN '404'::jsonb; END IF;
 END IF;
 RETURN coalesce((SELECT jsonb_agg(inventory.purchase_lot_json(l) ORDER BY r.recorded_at DESC,r.request_id DESC)
  FROM (SELECT x.* FROM inventory.purchase_receipt_lots x JOIN inventory.stock_receipts y ON y.request_id=x.receipt_id
   WHERE y.store_id=target_store AND y.offer_id=target_offer AND
    (before_id IS NULL OR (y.recorded_at,y.request_id)<(boundary.recorded_at,boundary.request_id))
   ORDER BY y.recorded_at DESC,y.request_id DESC LIMIT 100) l
  JOIN inventory.stock_receipts r ON r.request_id=l.receipt_id),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd

CREATE TABLE inventory.purchase_receipt_lots (
    receipt_id uuid NOT NULL,
    store_id bigint NOT NULL,
    stock_id uuid NOT NULL,
    lot_code text NOT NULL,
    expires_on date,
    CONSTRAINT purchase_receipt_lots_expires_on_check CHECK (((expires_on IS NULL) OR ((expires_on >= '1900-01-01'::date) AND (expires_on <= '2090-12-31'::date)))),
    CONSTRAINT purchase_receipt_lots_lot_code_check CHECK (((char_length(lot_code) >= 1) AND (char_length(lot_code) <= 80) AND (lot_code = btrim(lot_code)) AND (lot_code !~ '[[:cntrl:]]'::text)))
);

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_lot_json(l inventory.purchase_receipt_lots) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('requestId',r.request_id,'orderId',p.order_id,'itemId',r.offer_id,'stockId',l.stock_id,
 'lotCode',l.lot_code,'expiresOn',to_char(l.expires_on,'YYYY-MM-DD'),'quantity',r.quantity,'reference',r.reference,
 'branchId',r.receipt->'branchId','recordedAt',r.recorded_at)
 FROM inventory.stock_receipts r JOIN inventory.purchase_order_receipts p ON p.receipt_id=r.request_id
 WHERE r.request_id=l.receipt_id;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_lot_page(subject uuid, target_store bigint, target_offer bigint, before_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR inventory.is_variable_offer(target_store,target_offer)
 THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.purchase_lot_history(subject,target_store,target_offer,before_id);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_lot_search(subject uuid, target_store bigint, code text, before_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE boundary inventory.stock_receipts%ROWTYPE;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF code IS NULL OR char_length(code) NOT BETWEEN 1 AND 80 OR code<>btrim(code) OR code ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
 IF before_id IS NOT NULL THEN
  SELECT r.* INTO boundary FROM inventory.stock_receipts r
   JOIN inventory.purchase_receipt_lots l ON l.receipt_id=r.request_id
   JOIN inventory.purchase_order_receipts pr ON pr.receipt_id=r.request_id
   JOIN inventory.purchase_orders p ON p.id=pr.order_id AND p.measured_kind IS NULL
   WHERE r.request_id=before_id AND l.store_id=target_store AND l.lot_code=code;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 END IF;
 RETURN coalesce((SELECT jsonb_agg(inventory.purchase_lot_json(l) ORDER BY r.recorded_at DESC,r.request_id DESC)
  FROM (SELECT x.* FROM inventory.purchase_receipt_lots x JOIN inventory.stock_receipts y ON y.request_id=x.receipt_id
   JOIN inventory.purchase_order_receipts pr ON pr.receipt_id=x.receipt_id
   JOIN inventory.purchase_orders p ON p.id=pr.order_id AND p.measured_kind IS NULL
   WHERE x.store_id=target_store AND x.lot_code=code AND
    (before_id IS NULL OR (y.recorded_at,y.request_id)<(boundary.recorded_at,boundary.request_id))
   ORDER BY y.recorded_at DESC,y.request_id DESC LIMIT 100) l
   JOIN inventory.stock_receipts r ON r.request_id=l.receipt_id),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_order_history(subject uuid, target_store bigint, target_offer bigint, before_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb; boundary inventory.purchase_orders%ROWTYPE;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS
 (SELECT FROM catalog.store_items WHERE id=target_offer AND store_id=target_store) THEN RETURN '404'::jsonb; END IF;
 IF before_id IS NOT NULL THEN
  SELECT * INTO boundary FROM inventory.purchase_orders WHERE id=before_id AND store_id=target_store AND offer_id=target_offer;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 END IF;
 SELECT coalesce(jsonb_agg(row_data ORDER BY created_at DESC,id DESC),'[]'::jsonb) INTO result FROM (
  SELECT p.id,p.created_at,jsonb_build_object('id',p.id,'requestId',p.request_id,'storeId',p.store_id,
  'itemId',p.offer_id,'stockId',p.stock_id,'supplier',p.supplier,'quantity',p.quantity,'unit',p.unit,
  'cancelled',coalesce((SELECT c.quantity FROM inventory.purchase_order_cancellations c WHERE c.order_id=p.id),0),
  'received',coalesce((SELECT sum(r.quantity) FROM inventory.purchase_order_receipts l
   JOIN inventory.stock_receipts r ON r.request_id=l.receipt_id WHERE l.order_id=p.id),0)) || CASE WHEN p.supplier_id IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('supplierId',p.supplier_id) END row_data
  FROM inventory.purchase_orders p JOIN inventory.stock s ON s.id=p.stock_id
  WHERE p.store_id=target_store AND p.offer_id=target_offer
   AND (before_id IS NULL OR (p.created_at,p.id)<(boundary.created_at,boundary.id))
  ORDER BY p.created_at DESC,p.id DESC LIMIT 100
 ) rows;
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_order_page(subject uuid, target_store bigint, target_offer bigint, before_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR inventory.is_variable_offer(target_store,target_offer)
 THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.purchase_order_history(subject,target_store,target_offer,before_id);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_receipt_history(subject uuid, target_store bigint, target_offer bigint, order_key uuid, before_key uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE boundary inventory.stock_receipts%ROWTYPE;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS
  (SELECT FROM inventory.purchase_orders WHERE id=order_key AND store_id=target_store AND offer_id=target_offer)
 THEN RETURN '404'::jsonb; END IF;
 IF before_key IS NOT NULL THEN
  SELECT r.* INTO boundary FROM inventory.purchase_order_receipts l JOIN inventory.stock_receipts r ON r.request_id=l.receipt_id
   WHERE l.order_id=order_key AND r.request_id=before_key AND r.store_id=target_store AND r.offer_id=target_offer;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 END IF;
 RETURN coalesce((SELECT jsonb_agg(entry ORDER BY recorded_at DESC,request_id DESC) FROM (
  SELECT r.recorded_at,r.request_id,jsonb_build_object('orderId',order_key,'requestId',r.request_id,
   'storeId',r.store_id,'itemId',r.offer_id,'stockId',r.receipt->'stockId',
   'quantity',r.quantity,'reference',r.reference,'unit',r.receipt->'unit',
   'branchId',r.receipt->'branchId','branchName',branch.name,'lotCode',lot.lot_code,'expiresOn',to_char(lot.expires_on,'YYYY-MM-DD'),
   'recordedAt',r.recorded_at) entry
  FROM inventory.purchase_order_receipts link JOIN inventory.stock_receipts r ON r.request_id=link.receipt_id
  LEFT JOIN inventory.purchase_receipt_lots lot ON lot.receipt_id=r.request_id
  LEFT JOIN merchants.store_branches branch ON branch.store_id=r.store_id AND branch.id=(r.receipt->>'branchId')::uuid
  WHERE link.order_id=order_key AND r.store_id=target_store AND r.offer_id=target_offer
   AND (before_key IS NULL OR (r.recorded_at,r.request_id)<(boundary.recorded_at,boundary.request_id))
  ORDER BY r.recorded_at DESC,r.request_id DESC LIMIT 100
 ) page),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_receipt_page(subject uuid, target_store bigint, target_offer bigint, order_key uuid, before_key uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR inventory.is_variable_offer(target_store,target_offer)
 THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.purchase_receipt_history(subject,target_store,target_offer,order_key,before_key);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_rejection_history(subject uuid, target_store bigint, target_offer bigint, order_key uuid, before_key uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE boundary inventory.purchase_delivery_rejections%ROWTYPE;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS
  (SELECT FROM inventory.purchase_orders WHERE id=order_key AND store_id=target_store AND offer_id=target_offer)
  THEN RETURN '404'::jsonb; END IF;
 IF before_key IS NOT NULL THEN
  SELECT * INTO boundary FROM inventory.purchase_delivery_rejections WHERE request_id=before_key AND order_id=order_key;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 END IF;
 RETURN coalesce((SELECT jsonb_agg(inventory.purchase_rejection_json(r::inventory.purchase_delivery_rejections)
  ORDER BY r.recorded_at DESC,r.request_id DESC) FROM (
   SELECT * FROM inventory.purchase_delivery_rejections WHERE order_id=order_key AND
   (before_key IS NULL OR (recorded_at,request_id)<(boundary.recorded_at,boundary.request_id))
   ORDER BY recorded_at DESC,request_id DESC LIMIT 100
  ) r),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd

CREATE TABLE inventory.purchase_delivery_rejections (
    request_id uuid NOT NULL,
    order_id uuid NOT NULL,
    stock_id uuid NOT NULL,
    actor_id bigint NOT NULL,
    quantity integer NOT NULL,
    reference text NOT NULL,
    reason text NOT NULL,
    recorded_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT purchase_delivery_rejections_quantity_check CHECK ((quantity > 0)),
    CONSTRAINT purchase_delivery_rejections_reason_check CHECK (((char_length(reason) >= 1) AND (char_length(reason) <= 240) AND (reason = btrim(reason)) AND (reason !~ '[[:cntrl:]]'::text))),
    CONSTRAINT purchase_delivery_rejections_reference_check CHECK (((char_length(reference) >= 1) AND (char_length(reference) <= 120) AND (reference = btrim(reference)) AND (reference !~ '[[:cntrl:]]'::text)))
);

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_rejection_json(r inventory.purchase_delivery_rejections) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('requestId',r.request_id,'orderId',r.order_id,'stockId',r.stock_id,
  'quantity',r.quantity,'reference',r.reference,'reason',r.reason,'recordedAt',r.recorded_at);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_rejection_page(subject uuid, target_store bigint, target_offer bigint, order_key uuid, before_key uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR inventory.is_variable_offer(target_store,target_offer)
 THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.purchase_rejection_history(subject,target_store,target_offer,order_key,before_key);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.put_stock_lots(stock uuid, lots jsonb) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE entry jsonb;
BEGIN
 FOR entry IN SELECT value FROM jsonb_array_elements(lots) LOOP
  INSERT INTO inventory.stock_lot_balances(stock_id,lot_id,quantity)
  VALUES(stock,(entry->>'lotId')::uuid,(entry->>'quantity')::integer)
  ON CONFLICT(stock_id,lot_id) DO UPDATE SET quantity=inventory.stock_lot_balances.quantity+excluded.quantity;
 END LOOP;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.receive_branch_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.receive_branch_stock_legacy(subject,target_store,target_offer,request_key,target_stock,branch,units,delivery_reference);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.receive_branch_stock_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; parent inventory.stock%ROWTYPE; s inventory.stock%ROWTYPE;
 prior inventory.stock_receipts%ROWTYPE; enabled boolean; resulting bigint; receipt jsonb;
BEGIN
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR target_stock IS NULL OR
  branch IS NULL OR units IS NULL OR units<1 OR delivery_reference IS NULL OR
  char_length(delivery_reference) NOT BETWEEN 1 AND 120 OR delivery_reference<>btrim(delivery_reference) OR
  delivery_reference ~ '[[:cntrl:]]' THEN RETURN '400'::jsonb; END IF;
 SELECT m.person_id INTO actor FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE o.store_id=target_store AND l.provider_subject=subject FOR SHARE OF o,m,l,g;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.receipt:'||request_key::text,0));
 SELECT stock.* INTO parent FROM inventory.stock stock JOIN catalog.store_items i ON i.stock_id=stock.id
 WHERE i.store_id=target_store AND i.id=target_offer AND stock.id=target_stock AND stock.branch_id IS NULL
 FOR UPDATE OF stock;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO prior FROM inventory.stock_receipts WHERE request_id=request_key;
 IF FOUND THEN
  IF (prior.actor_id,prior.store_id,prior.offer_id,prior.quantity,prior.reference,prior.receipt->>'stockId',prior.receipt->>'branchId')
    =(actor,target_store,target_offer,units,delivery_reference,target_stock::text,branch::text)
  THEN RETURN prior.receipt; END IF;
  RETURN '409'::jsonb;
 END IF;
 SELECT b.enabled INTO enabled FROM merchants.store_branches b
 WHERE b.store_id=target_store AND b.id=branch FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF NOT enabled OR EXISTS(SELECT FROM catalog.store_items WHERE stock_id=parent.id AND revision=9223372036854775807)
 THEN RETURN '409'::jsonb; END IF;
 SELECT * INTO s FROM inventory.stock WHERE parent_stock_id=parent.id AND branch_id=branch FOR UPDATE;
 IF s.id IS NULL THEN
  INSERT INTO inventory.stock(sku_id,unit,available_qty,parent_stock_id,branch_store_id,branch_id)
  VALUES(parent.sku_id,parent.unit,0,parent.id,target_store,branch) RETURNING * INTO s;
  INSERT INTO inventory.movements(stock_id,kind,origin,unit,available_after) VALUES(s.id,'opening','native',s.unit,0);
 END IF;
 resulting:=s.available_qty::bigint+units;
 IF resulting>2147483647 OR EXISTS(SELECT FROM inventory.stock_receipts WHERE stock_id=s.id AND reference=delivery_reference)
 THEN RETURN '409'::jsonb; END IF;
 receipt:=jsonb_build_object('requestId',request_key,'storeId',target_store,'itemId',target_offer,'stockId',parent.id,
  'branchId',branch,'locationStockId',s.id,'reference',delivery_reference,'quantity',units,'unit',s.unit,
  'availableBefore',s.available_qty,'availableAfter',resulting);
 INSERT INTO inventory.stock_receipts(request_id,actor_id,store_id,offer_id,stock_id,reference,quantity,receipt)
 VALUES(request_key,actor,target_store,target_offer,s.id,delivery_reference,units,receipt);
 UPDATE inventory.stock SET available_qty=resulting WHERE id=s.id;
 INSERT INTO inventory.movements(stock_id,kind,origin,previous_unit,unit,available_before,available_after,quantity,receipt_id)
 VALUES(s.id,'receive','native',s.unit,s.unit,s.available_qty,resulting,units,request_key);
 PERFORM catalog.bump_stock_offer_revisions(parent.id);
 RETURN receipt;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.receive_measured_lot(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, target_stock uuid, units integer, delivery_reference text, code text, expiry date) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE prior inventory.measured_receipt_lots%ROWTYPE; result jsonb; receipt inventory.stock_receipts%ROWTYPE;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
  OR code IS NULL OR char_length(code) NOT BETWEEN 1 AND 80 OR code<>btrim(code) OR code ~ '[[:cntrl:]]'
  OR (expiry IS NOT NULL AND expiry NOT BETWEEN DATE '1900-01-01' AND DATE '2090-12-31')
 THEN RETURN '400'::jsonb; END IF;
 IF NOT EXISTS(SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
   WHERE i.store_id=target_store AND i.id=target_offer AND v.kind=$4 AND i.stock_id=target_stock)
 THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.receipt:'||request_key::text,0));
 IF EXISTS(SELECT FROM inventory.purchase_order_receipts WHERE receipt_id=request_key) THEN RETURN '409'::jsonb; END IF;
 SELECT * INTO prior FROM inventory.measured_receipt_lots WHERE receipt_id=request_key;
 IF FOUND THEN
  IF (prior.store_id,prior.stock_id,prior.lot_code,prior.expires_on)
    IS DISTINCT FROM (target_store,target_stock,code,expiry) THEN RETURN '409'::jsonb; END IF;
 ELSE
  IF EXISTS(SELECT FROM inventory.stock_receipts WHERE request_id=request_key)
    OR (expiry IS NOT NULL AND expiry<timezone('Asia/Aden',clock_timestamp())::date)
  THEN RETURN '409'::jsonb; END IF;
 END IF;
 PERFORM 1 FROM inventory.stock WHERE id=target_stock FOR UPDATE;
 IF EXISTS(SELECT FROM inventory.stock_lots l WHERE l.root_stock_id=target_stock
   AND l.code=receive_measured_lot.code AND l.expires_on IS DISTINCT FROM expiry)
 THEN RETURN '409'::jsonb; END IF;
 result:=inventory.receive_stock_legacy(subject,target_store,target_offer,request_key,target_stock,units,delivery_reference);
 IF jsonb_typeof(result) IS DISTINCT FROM 'object' THEN RETURN result; END IF;
 IF prior.receipt_id IS NULL THEN
  INSERT INTO inventory.measured_receipt_lots VALUES(request_key,target_store,target_stock,code,expiry) RETURNING * INTO prior;
 END IF;
 SELECT * INTO STRICT receipt FROM inventory.stock_receipts WHERE request_id=request_key;
 RETURN jsonb_build_object('receipt',result,'lot',jsonb_build_object('requestId',request_key,
  'stockId',target_stock,'code',prior.lot_code,'expiresOn',to_char(prior.expires_on,'YYYY-MM-DD'),
  'quantity',receipt.quantity,'unit',result->>'unit'));
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.receive_measured_purchase(subject uuid, target_store bigint, target_offer bigint, kind text, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text, code text, expiry date) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT
  inventory.measured_purchase_matches(target_store,target_offer,kind,order_key,target_stock)
 THEN RETURN '404'::jsonb; END IF;
 IF code IS NULL THEN
  IF expiry IS NOT NULL THEN RETURN '400'::jsonb; END IF;
  result:=inventory.receive_purchase_order_legacy(subject,target_store,target_offer,order_key,request_key,
    target_stock,branch,units,delivery_reference);
  IF jsonb_typeof(result) IS DISTINCT FROM 'object' THEN RETURN result; END IF;
  RETURN jsonb_build_object('receipt',result,'lot',NULL);
 END IF;
 RETURN inventory.receive_purchase_lot_legacy(subject,target_store,target_offer,order_key,request_key,
   target_stock,branch,units,delivery_reference,code,expiry);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.receive_measured_stock(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, target_stock uuid, units integer, delivery_reference text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
BEGIN
 IF NOT EXISTS(SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
   WHERE i.store_id=target_store AND i.id=target_offer AND v.kind=$4) THEN RETURN '404'::jsonb; END IF;
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.receipt:'||request_key::text,0));
 IF EXISTS(SELECT FROM inventory.purchase_order_receipts WHERE receipt_id=request_key) THEN RETURN '409'::jsonb; END IF;
 IF EXISTS(SELECT FROM inventory.measured_receipt_lots WHERE receipt_id=request_key)
 THEN RETURN '409'::jsonb; END IF;
 RETURN inventory.receive_stock_legacy(subject,target_store,target_offer,request_key,target_stock,units,delivery_reference);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.receive_purchase_lot(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text, code text, expiry date) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.receive_purchase_lot_legacy(subject,target_store,target_offer,order_key,request_key,target_stock,branch,units,delivery_reference,code,expiry);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.receive_purchase_lot_legacy(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text, code text, expiry date) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE prior inventory.purchase_receipt_lots%ROWTYPE; receipt jsonb; l inventory.purchase_receipt_lots%ROWTYPE;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF code IS NULL OR char_length(code) NOT BETWEEN 1 AND 80 OR code<>btrim(code) OR code ~ '[[:cntrl:]]' OR
  (expiry IS NOT NULL AND expiry NOT BETWEEN DATE '1900-01-01' AND DATE '2090-12-31') THEN RETURN '400'::jsonb; END IF;
 PERFORM 1 FROM inventory.purchase_orders WHERE id=order_key AND store_id=target_store
  AND offer_id=target_offer AND stock_id=target_stock FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.receipt:'||request_key::text,0));
 SELECT * INTO prior FROM inventory.purchase_receipt_lots WHERE receipt_id=request_key;
 IF FOUND THEN
  IF (prior.store_id,prior.stock_id,prior.lot_code,prior.expires_on)
   IS DISTINCT FROM (target_store,target_stock,code,expiry) THEN RETURN '409'::jsonb; END IF;
 ELSE
  IF EXISTS(SELECT FROM inventory.stock_receipts WHERE request_id=request_key) THEN RETURN '409'::jsonb; END IF;
  IF expiry IS NOT NULL AND expiry<timezone('Asia/Aden',clock_timestamp())::date THEN RETURN '409'::jsonb; END IF;
 END IF;
 PERFORM 1 FROM inventory.stock WHERE id=target_stock FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF EXISTS(SELECT FROM inventory.purchase_receipt_lots WHERE store_id=target_store AND stock_id=target_stock
  AND lot_code=code AND expires_on IS DISTINCT FROM expiry) THEN RETURN '409'::jsonb; END IF;
 IF EXISTS(SELECT FROM inventory.stock_lots sl WHERE sl.root_stock_id=target_stock
  AND sl.code=receive_purchase_lot_legacy.code AND sl.expires_on IS DISTINCT FROM expiry) THEN RETURN '409'::jsonb; END IF;
 receipt:=inventory.receive_purchase_order_base(subject,target_store,target_offer,order_key,request_key,target_stock,branch,units,delivery_reference);
 IF jsonb_typeof(receipt) IS DISTINCT FROM 'object' THEN RETURN receipt; END IF;
 IF prior.receipt_id IS NULL THEN
  INSERT INTO inventory.purchase_receipt_lots VALUES(request_key,target_store,target_stock,code,expiry) RETURNING * INTO l;
 ELSE l:=prior; END IF;
 RETURN jsonb_build_object('receipt',receipt,'lot',inventory.purchase_lot_json(l));
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.receive_purchase_order(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.receive_purchase_order_legacy(subject,target_store,target_offer,order_key,request_key,target_stock,branch,units,delivery_reference);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.receive_purchase_order_base(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE p inventory.purchase_orders%ROWTYPE; received bigint; receipt jsonb; linked uuid; epoch bigint;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO p FROM inventory.purchase_orders WHERE id=order_key AND store_id=target_store
  AND offer_id=target_offer AND stock_id=target_stock FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR units IS NULL OR units<1 THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.receipt:'||request_key::text,0));
 SELECT order_id INTO linked FROM inventory.purchase_order_receipts WHERE receipt_id=request_key;
 IF FOUND AND linked<>order_key THEN RETURN '409'::jsonb; END IF;
 IF linked IS NULL THEN
  IF EXISTS(SELECT FROM inventory.purchase_order_cancellations WHERE order_id=order_key) THEN RETURN '409'::jsonb; END IF;
  IF NOT EXISTS(SELECT FROM inventory.stock WHERE id=target_stock AND unit=p.unit FOR UPDATE) THEN RETURN '409'::jsonb; END IF;
  SELECT coalesce(max(id),0) INTO epoch FROM inventory.movements WHERE stock_id=target_stock AND kind='unit_recount';
  IF p.stock_unit_epoch<>epoch THEN RETURN '409'::jsonb; END IF;
  IF EXISTS(SELECT FROM inventory.stock_receipts WHERE request_id=request_key) THEN RETURN '409'::jsonb; END IF;
  SELECT coalesce(sum(r.quantity),0) INTO received FROM inventory.purchase_order_receipts l
   JOIN inventory.stock_receipts r ON r.request_id=l.receipt_id WHERE l.order_id=order_key;
  IF received+units>p.quantity THEN RETURN '409'::jsonb; END IF;
 END IF;
 IF branch IS NULL THEN
  receipt:=inventory.receive_stock_legacy(subject,target_store,target_offer,request_key,target_stock,units,delivery_reference);
 ELSE
  receipt:=inventory.receive_branch_stock_legacy(subject,target_store,target_offer,request_key,target_stock,branch,units,delivery_reference);
 END IF;
 IF jsonb_typeof(receipt)<>'object' THEN RETURN receipt; END IF;
 IF linked IS NULL THEN INSERT INTO inventory.purchase_order_receipts VALUES(request_key,order_key); END IF;
 RETURN receipt;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.receive_purchase_order_legacy(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM inventory.purchase_orders WHERE id=order_key AND store_id=target_store
  AND offer_id=target_offer AND stock_id=target_stock FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.receipt:'||request_key::text,0));
 IF EXISTS(SELECT FROM inventory.purchase_receipt_lots WHERE receipt_id=request_key) THEN RETURN '409'::jsonb; END IF;
 RETURN inventory.receive_purchase_order_base(subject,target_store,target_offer,order_key,request_key,target_stock,branch,units,delivery_reference);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.receive_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, units integer, delivery_reference text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.receive_stock_legacy(subject,target_store,target_offer,request_key,target_stock,units,delivery_reference);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.receive_stock_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, units integer, delivery_reference text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; s inventory.stock%ROWTYPE; prior inventory.stock_receipts%ROWTYPE;
 resulting bigint; receipt jsonb;
BEGIN
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR target_stock IS NULL OR
  units IS NULL OR units<1 OR delivery_reference IS NULL OR char_length(delivery_reference) NOT BETWEEN 1 AND 120 OR
  delivery_reference<>btrim(delivery_reference) OR delivery_reference ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
 SELECT m.person_id INTO actor FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE o.store_id=target_store AND l.provider_subject=subject FOR SHARE OF o,m,l,g;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.receipt:'||request_key::text,0));
 SELECT stock.* INTO s FROM inventory.stock stock JOIN catalog.store_items i ON i.stock_id=stock.id
 WHERE i.store_id=target_store AND i.id=target_offer AND stock.id=target_stock AND stock.branch_id IS NULL
 FOR UPDATE OF stock;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO prior FROM inventory.stock_receipts WHERE request_id=request_key;
 IF FOUND THEN
  IF (prior.actor_id,prior.store_id,prior.offer_id,prior.stock_id,prior.quantity,prior.reference)
    =(actor,target_store,target_offer,target_stock,units,delivery_reference) THEN RETURN prior.receipt; END IF;
  RETURN '409'::jsonb;
 END IF;
 resulting:=s.available_qty::bigint+units;
 IF resulting>2147483647 OR EXISTS(SELECT FROM catalog.store_items WHERE stock_id=s.id AND revision=9223372036854775807)
  OR EXISTS(SELECT FROM inventory.stock_receipts WHERE stock_id=s.id AND reference=delivery_reference)
 THEN RETURN '409'::jsonb; END IF;
 receipt:=jsonb_build_object('requestId',request_key,'storeId',target_store,'itemId',target_offer,'stockId',s.id,
  'reference',delivery_reference,'quantity',units,'unit',s.unit,'availableBefore',s.available_qty,'availableAfter',resulting);
 INSERT INTO inventory.stock_receipts(request_id,actor_id,store_id,offer_id,stock_id,reference,quantity,receipt)
 VALUES(request_key,actor,target_store,target_offer,s.id,delivery_reference,units,receipt);
 UPDATE inventory.stock SET available_qty=resulting WHERE id=s.id;
 INSERT INTO inventory.movements(stock_id,kind,origin,previous_unit,unit,available_before,available_after,quantity,receipt_id)
 VALUES(s.id,'receive','native',s.unit,s.unit,s.available_qty,resulting,units,request_key);
 PERFORM catalog.bump_stock_offer_revisions(s.id);
 RETURN receipt;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.record_received_lot() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE r inventory.stock_receipts%ROWTYPE; l uuid; stock_unit text; location uuid;
BEGIN
 SELECT * INTO STRICT r FROM inventory.stock_receipts WHERE request_id=NEW.receipt_id;
 SELECT unit INTO STRICT stock_unit FROM inventory.stock WHERE id=NEW.stock_id;
 location:=coalesce((r.receipt->>'locationStockId')::uuid,NEW.stock_id);
 INSERT INTO inventory.stock_lots(root_stock_id,code,expires_on,unit)
 VALUES(NEW.stock_id,NEW.lot_code,NEW.expires_on,stock_unit)
 ON CONFLICT(root_stock_id,code,unit) DO NOTHING;
 SELECT id INTO STRICT l FROM inventory.stock_lots
 WHERE root_stock_id=NEW.stock_id AND code=NEW.lot_code AND unit=stock_unit AND expires_on IS NOT DISTINCT FROM NEW.expires_on;
 PERFORM inventory.put_stock_lots(location,jsonb_build_array(jsonb_build_object('lotId',l,'quantity',r.quantity)));
 RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.record_stock_shipment(subject uuid, target_store bigint, target_offer bigint, request_key uuid, shipment_key uuid, target_stock uuid, branch uuid, action text, units integer, reference text) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT inventory.record_stock_shipment_lot(subject,target_store,target_offer,request_key,shipment_key,target_stock,branch,action,units,reference,NULL,false);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.record_stock_shipment_lot(subject uuid, target_store bigint, target_offer bigint, request_key uuid, shipment_key uuid, target_stock uuid, branch uuid, action text, units integer, reference text, lot uuid, untracked boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.record_stock_shipment_lot_legacy(subject,target_store,target_offer,request_key,shipment_key,target_stock,branch,action,units,reference,lot,untracked);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.record_stock_shipment_lot_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, shipment_key uuid, target_stock uuid, branch uuid, action text, units integer, reference text, lot uuid, untracked boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; s inventory.stock%ROWTYPE; located inventory.stock%ROWTYPE;
 p inventory.stock_shipments%ROWTYPE; old inventory.stock_shipment_events%ROWTYPE;
 intent jsonb; result jsonb; enabled boolean; remaining bigint; after_qty bigint; movement_stock uuid;
 movement_kind text; before_qty integer; movement_unit text;
 tracked bigint; kinds bigint; loose bigint; selected_qty integer;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR
 action IS NULL OR action NOT IN ('dispatch','receive','return','loss') OR units IS NULL OR units<1 OR
 reference IS NULL OR char_length(reference) NOT BETWEEN 1 AND 120 OR reference<>btrim(reference) OR reference ~ '[[:cntrl:]]' OR
 (action='dispatch' AND (shipment_key IS NOT NULL OR target_stock IS NULL OR branch IS NULL)) OR
 (action<>'dispatch' AND (shipment_key IS NULL OR target_stock IS NOT NULL OR branch IS NOT NULL))
 THEN RETURN '400'::jsonb; END IF;
 IF untracked IS NULL OR (lot IS NOT NULL AND (lot='00000000-0000-0000-0000-000000000000'::uuid OR untracked))
  OR (action='dispatch' AND (lot IS NOT NULL OR untracked)) THEN RETURN '400'::jsonb; END IF;
 intent:=jsonb_build_object('store',target_store,'offer',target_offer,'shipment',shipment_key,'stock',target_stock,
  'branch',branch,'action',action,'units',units,'reference',reference);
 IF lot IS NOT NULL THEN intent:=intent||jsonb_build_object('lotId',lot); END IF;
 IF untracked THEN intent:=intent||jsonb_build_object('untracked',true); END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.shipment:'||request_key::text,0));
 SELECT * INTO old FROM inventory.stock_shipment_events WHERE request_id=request_key;
 IF FOUND THEN
  IF old.actor_id=actor AND old.intent=intent THEN RETURN old.result; END IF;
  RETURN '409'::jsonb;
 END IF;
 IF action='dispatch' THEN
  SELECT stock.* INTO s FROM inventory.stock stock JOIN catalog.store_items i ON i.stock_id=stock.id
   WHERE i.store_id=target_store AND i.id=target_offer AND stock.id=target_stock AND stock.branch_id IS NULL FOR UPDATE OF stock;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT b.enabled INTO enabled FROM merchants.store_branches b WHERE b.store_id=target_store AND b.id=branch FOR SHARE;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  IF NOT enabled OR s.available_qty<units OR EXISTS(SELECT FROM inventory.stock_shipments sh WHERE sh.stock_id=s.id AND sh.reference=record_stock_shipment_lot_legacy.reference)
   OR EXISTS(SELECT FROM catalog.store_items WHERE stock_id=s.id AND revision=9223372036854775807)
  THEN RETURN '409'::jsonb; END IF;
  INSERT INTO inventory.stock_shipments(id,actor_id,store_id,offer_id,stock_id,branch_id,unit,reference,quantity)
   VALUES(request_key,actor,target_store,target_offer,s.id,branch,s.unit,reference,units) RETURNING * INTO p;
  movement_stock:=s.id; movement_kind:='transfer_out'; before_qty:=s.available_qty;
  after_qty:=s.available_qty::bigint-units; movement_unit:=s.unit;
  UPDATE inventory.stock SET available_qty=after_qty WHERE id=s.id;
 ELSE
  SELECT * INTO p FROM inventory.stock_shipments WHERE id=shipment_key AND store_id=target_store AND offer_id=target_offer FOR UPDATE;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  remaining:=p.quantity::bigint-p.received-p.returned-p.lost;
  IF units>remaining THEN RETURN '409'::jsonb; END IF;
  SELECT coalesce(sum(quantity::bigint),0),count(*) FILTER(WHERE quantity>0)
   INTO tracked,kinds FROM inventory.shipment_lot_balances WHERE shipment_id=p.id;
  loose:=remaining-tracked;
  IF loose<0 THEN RETURN '409'::jsonb; END IF;
  IF lot IS NOT NULL THEN
   SELECT quantity INTO selected_qty FROM inventory.shipment_lot_balances WHERE shipment_id=p.id AND lot_id=lot;
   IF NOT FOUND OR selected_qty<units THEN RETURN '409'::jsonb; END IF;
  ELSIF untracked THEN
   IF loose<units THEN RETURN '409'::jsonb; END IF;
  ELSIF kinds+(CASE WHEN loose>0 THEN 1 ELSE 0 END)>1 THEN RETURN '409'::jsonb;
  END IF;
  SELECT * INTO s FROM inventory.stock WHERE id=p.stock_id FOR UPDATE;
  IF NOT FOUND OR s.unit<>p.unit OR EXISTS(SELECT FROM catalog.store_items WHERE stock_id=s.id AND revision=9223372036854775807)
  THEN RETURN '409'::jsonb; END IF;
  IF action='receive' THEN
   SELECT b.enabled INTO enabled FROM merchants.store_branches b WHERE b.store_id=target_store AND b.id=p.branch_id FOR SHARE;
   IF NOT FOUND OR NOT enabled THEN RETURN '409'::jsonb; END IF;
   SELECT * INTO located FROM inventory.stock WHERE parent_stock_id=s.id AND branch_id=p.branch_id FOR UPDATE;
   IF coalesce(located.available_qty,0)::bigint+units>2147483647 THEN RETURN '409'::jsonb; END IF;
   IF located.id IS NULL THEN
    INSERT INTO inventory.stock(sku_id,unit,available_qty,parent_stock_id,branch_store_id,branch_id)
    VALUES(s.sku_id,s.unit,0,s.id,target_store,p.branch_id) RETURNING * INTO located;
    INSERT INTO inventory.movements(stock_id,kind,origin,unit,available_after) VALUES(located.id,'opening','native',s.unit,0);
   END IF;
   movement_stock:=located.id; movement_kind:='transfer_in'; before_qty:=located.available_qty;
   after_qty:=located.available_qty::bigint+units; movement_unit:=located.unit;
   UPDATE inventory.stock SET available_qty=after_qty WHERE id=located.id;
   UPDATE inventory.stock_shipments SET received=received+units WHERE id=p.id RETURNING * INTO p;
  ELSIF action='return' THEN
   IF s.available_qty::bigint+units>2147483647 THEN RETURN '409'::jsonb; END IF;
   movement_stock:=s.id; movement_kind:='transfer_in'; before_qty:=s.available_qty;
   after_qty:=s.available_qty::bigint+units; movement_unit:=s.unit;
   UPDATE inventory.stock SET available_qty=after_qty WHERE id=s.id;
   UPDATE inventory.stock_shipments SET returned=returned+units WHERE id=p.id RETURNING * INTO p;
  ELSE
   UPDATE inventory.stock_shipments SET lost=lost+units WHERE id=p.id RETURNING * INTO p;
  END IF;
 END IF;
 result:=inventory.shipment_json(p);
 INSERT INTO inventory.stock_shipment_events(request_id,shipment_id,actor_id,intent,result)
 VALUES(request_key,p.id,actor,intent,result);
 IF movement_stock IS NOT NULL THEN
  INSERT INTO inventory.movements(stock_id,kind,origin,previous_unit,unit,available_before,available_after,quantity,shipment_event_id)
  VALUES(movement_stock,movement_kind,'native',movement_unit,movement_unit,before_qty,after_qty,units,request_key);
  PERFORM catalog.bump_stock_offer_revisions(s.id);
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.recount_available(target_stock uuid, stock_unit text, new_quantity integer) RETURNS void
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE old_stock inventory.stock%ROWTYPE;
BEGIN
 SELECT * INTO STRICT old_stock FROM inventory.stock WHERE id=target_stock FOR UPDATE;
 IF old_stock.unit=stock_unit AND old_stock.available_qty=new_quantity THEN RETURN; END IF;
 IF inventory.has_counted_lots(target_stock) OR inventory.stock_in_delivery_custody(target_stock) THEN
  RAISE EXCEPTION 'Allocation-specific count required' USING ERRCODE='40001';
 END IF;
 IF old_stock.unit<>stock_unit AND EXISTS(
  SELECT FROM inventory.reservations WHERE stock_id=target_stock AND state='held'
 ) THEN RAISE EXCEPTION 'Cannot relabel held stock'; END IF;
 UPDATE inventory.stock SET unit=stock_unit,available_qty=new_quantity WHERE id=target_stock;
 INSERT INTO inventory.movements(stock_id,kind,origin,previous_unit,unit,available_before,available_after)
 VALUES(target_stock,CASE WHEN old_stock.unit=stock_unit THEN 'recount' ELSE 'unit_recount' END,
  'native',old_stock.unit,stock_unit,old_stock.available_qty,new_quantity);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.reject_measured_purchase(subject uuid, target_store bigint, target_offer bigint, kind text, order_key uuid, request_key uuid, target_stock uuid, units integer, delivery_reference text, delivery_reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT
  inventory.measured_purchase_matches(target_store,target_offer,kind,order_key,target_stock)
 THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.reject_purchase_delivery_legacy(subject,target_store,target_offer,order_key,request_key,
  target_stock,units,delivery_reference,delivery_reason);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.reject_purchase_delivery(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, units integer, delivery_reference text, delivery_reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.reject_purchase_delivery_legacy(subject,target_store,target_offer,order_key,request_key,target_stock,units,delivery_reference,delivery_reason);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.reject_purchase_delivery_legacy(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, units integer, delivery_reference text, delivery_reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; p inventory.purchase_orders%ROWTYPE; r inventory.purchase_delivery_rejections%ROWTYPE; received bigint;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR units IS NULL OR units<1 OR
  delivery_reference IS NULL OR char_length(delivery_reference) NOT BETWEEN 1 AND 120 OR
  delivery_reference<>btrim(delivery_reference) OR delivery_reference ~ '[[:cntrl:]]' OR
  delivery_reason IS NULL OR char_length(delivery_reason) NOT BETWEEN 1 AND 240 OR
  delivery_reason<>btrim(delivery_reason) OR delivery_reason ~ '[[:cntrl:]]' THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO p FROM inventory.purchase_orders WHERE id=order_key AND store_id=target_store
  AND offer_id=target_offer AND stock_id=target_stock FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.purchase-rejection:'||request_key::text,0));
 SELECT * INTO r FROM inventory.purchase_delivery_rejections WHERE request_id=request_key;
 IF FOUND THEN
  IF (r.order_id,r.stock_id,r.actor_id,r.quantity,r.reference,r.reason) IS DISTINCT FROM
     (order_key,target_stock,actor,units,delivery_reference,delivery_reason) THEN RETURN '409'::jsonb; END IF;
 ELSE
  IF EXISTS(SELECT FROM inventory.purchase_delivery_rejections WHERE order_id=order_key AND reference=delivery_reference)
   OR EXISTS(SELECT FROM inventory.purchase_order_cancellations WHERE order_id=order_key) THEN RETURN '409'::jsonb; END IF;
  SELECT coalesce(sum(s.quantity),0) INTO received FROM inventory.purchase_order_receipts l
   JOIN inventory.stock_receipts s ON s.request_id=l.receipt_id WHERE l.order_id=order_key;
  IF units>p.quantity-received THEN RETURN '409'::jsonb; END IF;
  INSERT INTO inventory.purchase_delivery_rejections(request_id,order_id,stock_id,actor_id,quantity,reference,reason)
   VALUES(request_key,order_key,target_stock,actor,units,delivery_reference,delivery_reason) RETURNING * INTO r;
 END IF;
 RETURN inventory.purchase_rejection_json(r);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.replace_expired_order_lots(target_order bigint, expected bigint, actor bigint) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE r record; e record; old_lots jsonb; kept jsonb; expired jsonb; replacement jsonb;
 units integer; found_units bigint; audit jsonb:='[]'::jsonb; root uuid; today date;
BEGIN
 -- Lock root stock before location stock, matching order resolution.
 PERFORM s.id FROM inventory.stock s WHERE s.id IN (
  SELECT x.catalog_stock_id FROM inventory.reservations h JOIN inventory.stock x ON x.id=h.stock_id
  WHERE h.order_id=target_order AND h.state='held'
 ) ORDER BY s.id FOR UPDATE;
 PERFORM s.id FROM inventory.stock s WHERE s.id IN (
  SELECT stock_id FROM inventory.reservations WHERE order_id=target_order AND state='held'
 ) ORDER BY s.id FOR UPDATE;
 today:=timezone('Asia/Aden',clock_timestamp())::date;
 FOR r IN SELECT h.stock_id,h.unit,h.quantity,s.available_qty,s.catalog_stock_id
  FROM inventory.reservations h JOIN inventory.stock s ON s.id=h.stock_id
  WHERE h.order_id=target_order AND h.state='held' ORDER BY h.stock_id FOR UPDATE OF h
 LOOP
  SELECT a.lots INTO old_lots FROM inventory.reservation_lot_allocations a
   WHERE a.order_id=target_order AND a.stock_id=r.stock_id FOR UPDATE;
  IF NOT FOUND THEN CONTINUE; END IF;
  SELECT coalesce(jsonb_agg(v ORDER BY n) FILTER (WHERE NOT is_expired),'[]'::jsonb),
         coalesce(jsonb_agg(v ORDER BY n) FILTER (WHERE is_expired),'[]'::jsonb)
  INTO kept,expired FROM (
   SELECT v,n,coalesce(l.expires_on<today,false) AS is_expired
   FROM jsonb_array_elements(old_lots) WITH ORDINALITY x(v,n)
   JOIN inventory.stock_lots l ON l.id=(v->>'lotId')::uuid
  ) entries;
  SELECT coalesce(sum((v->>'quantity')::integer),0)::integer INTO units FROM jsonb_array_elements(expired) v;
  IF units=0 THEN CONTINUE; END IF;
  IF EXISTS (SELECT FROM jsonb_array_elements(old_lots) v
    LEFT JOIN inventory.stock_lots l ON l.id=(v->>'lotId')::uuid
    WHERE l.id IS NULL OR l.root_stock_id<>r.catalog_stock_id OR l.unit<>r.unit
      OR (v->>'quantity')::integer<1) OR
     (SELECT coalesce(sum((v->>'quantity')::integer),0) FROM jsonb_array_elements(old_lots) v)>r.quantity
  THEN RAISE EXCEPTION 'Invalid held lot allocation' USING ERRCODE='40001'; END IF;
  replacement:=inventory.take_stock_lots(r.stock_id,units,r.available_qty,false);
  SELECT coalesce(sum((v->>'quantity')::integer),0) INTO found_units FROM jsonb_array_elements(replacement) v;
  IF found_units<>units THEN RAISE EXCEPTION 'Insufficient tracked replacement' USING ERRCODE='40001'; END IF;
  PERFORM inventory.put_stock_lots(r.stock_id,expired);
  -- Merge repeated lot IDs so later review and release retain exact quantities.
  SELECT jsonb_agg(jsonb_build_object('lotId',lot_id,'quantity',qty) ORDER BY lot_id) INTO kept
  FROM (SELECT (v->>'lotId')::uuid AS lot_id,sum((v->>'quantity')::integer)::integer AS qty
   FROM jsonb_array_elements(kept||replacement) v GROUP BY 1) merged;
  UPDATE inventory.reservation_lot_allocations SET lots=kept
   WHERE order_id=target_order AND stock_id=r.stock_id;
  audit:=audit||jsonb_build_array(jsonb_build_object('stockId',r.stock_id,'before',old_lots,'after',kept));
 END LOOP;
 IF jsonb_array_length(audit)=0 THEN RETURN false; END IF;
 FOR root IN SELECT DISTINCT s.catalog_stock_id FROM jsonb_array_elements(audit) a
  JOIN inventory.stock s ON s.id=(a->>'stockId')::uuid ORDER BY s.catalog_stock_id
 LOOP
  IF EXISTS(SELECT FROM catalog.store_items WHERE stock_id=root AND revision=9223372036854775807)
  THEN RAISE EXCEPTION 'Offer revision exhausted' USING ERRCODE='40001'; END IF;
  PERFORM catalog.bump_stock_offer_revisions(root);
 END LOOP;
 INSERT INTO inventory.expired_hold_replacements(order_id,expected_revision,actor_id,allocations)
 VALUES(target_order,expected,actor,audit);
 RETURN true;
EXCEPTION WHEN serialization_failure THEN
 -- The exception block rolls back every lot change in this attempt.
 RETURN false;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.replenishment_evidence(subject uuid, target_store bigint, target_offer bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 -- All evidence is read in one statement snapshot, including the current unit.
 WITH root AS (
  SELECT s.* FROM catalog.store_items i JOIN inventory.stock s ON s.id=i.stock_id
  WHERE i.store_id=target_store AND i.id=target_offer AND s.parent_stock_id IS NULL
 ), boundary AS (
  SELECT r.*, (SELECT max(recorded_at) FROM inventory.movements WHERE stock_id=r.id AND kind='unit_recount') AS unit_since,
   (SELECT coalesce(max(id),0) FROM inventory.movements WHERE stock_id=r.id AND kind='unit_recount') AS epoch,
   (SELECT min(recorded_at) FROM inventory.movements WHERE stock_id=r.id AND kind='opening') AS opened
  FROM root r
 ), basis AS (
  SELECT b.*, greatest(0,least(28,coalesce(floor(extract(epoch FROM
   (statement_timestamp()-greatest(b.opened,b.unit_since)))/86400)::integer,0))) AS days FROM boundary b
 ), pool AS (
  SELECT s.id,s.available_qty FROM inventory.stock s CROSS JOIN basis r
  LEFT JOIN merchants.store_branches b ON b.store_id=s.branch_store_id AND b.id=s.branch_id
  WHERE (s.id=r.id OR (s.parent_stock_id=r.id AND b.enabled)) AND s.unit=r.unit
 ), progress AS (
  SELECT p.unit,p.stock_unit_epoch,
   p.quantity::numeric-coalesce((SELECT sum(t.quantity::numeric) FROM inventory.purchase_order_receipts l
    JOIN inventory.stock_receipts t ON t.request_id=l.receipt_id WHERE l.order_id=p.id),0)
   -coalesce((SELECT c.quantity FROM inventory.purchase_order_cancellations c WHERE c.order_id=p.id),0) AS remaining
  FROM inventory.purchase_orders p JOIN basis r ON p.stock_id=r.id
  WHERE p.store_id=target_store
 )
 SELECT jsonb_build_object('storeId',target_store,'itemId',target_offer,'stockId',r.id,'unit',r.unit,
  'historyDays',r.days,'unitEpoch',r.epoch::text,
  'available',coalesce((SELECT sum(inventory.saleable_lot_qty(id,available_qty)::numeric) FROM pool),0)::text,
  'consumed',coalesce((SELECT sum(m.quantity::numeric) FROM inventory.movements m
   JOIN inventory.stock s ON s.id=m.stock_id
   WHERE (s.id=r.id OR s.parent_stock_id=r.id) AND m.unit=r.unit AND m.kind='consume'
   AND m.origin='native' AND m.id>r.epoch AND m.recorded_at>statement_timestamp()-make_interval(days=>r.days)
   AND m.recorded_at<=statement_timestamp()),0)::text,
  'incoming',coalesce((SELECT sum(remaining) FROM progress WHERE remaining>0 AND unit=r.unit
    AND stock_unit_epoch=r.epoch),0)::text,
  'unverifiedOrders',(SELECT count(*)::text FROM progress WHERE remaining>0 AND
    (unit<>r.unit OR stock_unit_epoch<>r.epoch)))
 INTO result FROM basis r;
 RETURN coalesce(result,'404'::jsonb);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.reserve(target_order bigint, target_stock uuid, stock_unit text, demand integer) RETURNS void
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE old_stock inventory.stock%ROWTYPE;
BEGIN
    SELECT * INTO STRICT old_stock FROM inventory.stock WHERE id=target_stock FOR UPDATE;
    IF demand<=0 OR old_stock.unit<>stock_unit OR old_stock.available_qty<demand
    THEN RAISE EXCEPTION 'Invalid stock reservation'; END IF;
    INSERT INTO inventory.reservations(order_id,stock_id,unit,quantity,state,origin)
    VALUES(target_order,target_stock,stock_unit,demand,'held','native');
    UPDATE inventory.stock SET available_qty=available_qty-demand WHERE id=target_stock;
    INSERT INTO inventory.movements
        (stock_id,order_id,kind,origin,previous_unit,unit,available_before,available_after,quantity)
    VALUES(target_stock,target_order,'reserve','native',stock_unit,stock_unit,
           old_stock.available_qty,old_stock.available_qty-demand,demand);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.saleable_lot_qty(stock uuid, available integer) RETURNS integer
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT (available-coalesce((SELECT sum(b.quantity::bigint) FROM inventory.stock_lot_balances b
  JOIN inventory.stock_lots l ON l.id=b.lot_id WHERE b.stock_id=stock
  AND l.expires_on<timezone('Asia/Aden',statement_timestamp())::date),0))::integer;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.set_supplier_active(subject uuid, target_store bigint, supplier uuid, expected bigint, enabled boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE s inventory.suppliers%ROWTYPE;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF expected IS NULL OR expected<1 OR expected=9223372036854775807 OR enabled IS NULL THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO s FROM inventory.suppliers WHERE id=supplier AND store_id=target_store FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF s.revision=expected+1 AND s.active=enabled THEN RETURN inventory.supplier_json(s); END IF;
 IF s.revision<>expected THEN RETURN '409'::jsonb; END IF;
 IF s.active=enabled THEN RETURN inventory.supplier_json(s); END IF;
 UPDATE inventory.suppliers SET active=enabled,revision=revision+1 WHERE id=supplier RETURNING * INTO s;
 RETURN inventory.supplier_json(s);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.shipment_events(subject uuid, target_store bigint, target_offer bigint, shipment uuid, before_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE boundary inventory.stock_shipment_events%ROWTYPE;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS
 (SELECT FROM inventory.stock_shipments WHERE id=shipment AND store_id=target_store AND offer_id=target_offer)
 THEN RETURN '404'::jsonb; END IF;
 IF before_id IS NOT NULL THEN
  SELECT * INTO boundary FROM inventory.stock_shipment_events WHERE request_id=before_id AND shipment_id=shipment;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 END IF;
 RETURN coalesce((SELECT jsonb_agg(jsonb_build_object('requestId',e.request_id,'action',e.intent->>'action',
  'quantity',(e.intent->>'units')::integer,'reference',e.intent->>'reference','recordedAt',e.recorded_at)
  || CASE WHEN e.intent ? 'lotId' THEN jsonb_build_object('lotId',e.intent->'lotId')
          WHEN e.intent ? 'untracked' THEN jsonb_build_object('untracked',true) ELSE '{}'::jsonb END
  ORDER BY e.recorded_at DESC,e.request_id DESC) FROM (
   SELECT * FROM inventory.stock_shipment_events WHERE shipment_id=shipment
    AND (before_id IS NULL OR (recorded_at,request_id)<(boundary.recorded_at,boundary.request_id))
   ORDER BY recorded_at DESC,request_id DESC LIMIT 100) e),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd

CREATE TABLE inventory.stock_shipments (
    id uuid NOT NULL,
    actor_id bigint NOT NULL,
    store_id bigint NOT NULL,
    offer_id bigint NOT NULL,
    stock_id uuid NOT NULL,
    branch_id uuid NOT NULL,
    unit text NOT NULL,
    reference text NOT NULL,
    quantity integer NOT NULL,
    received integer DEFAULT 0 NOT NULL,
    returned integer DEFAULT 0 NOT NULL,
    lost integer DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT stock_shipments_check CHECK (((((received)::bigint + returned) + lost) <= quantity)),
    CONSTRAINT stock_shipments_lost_check CHECK ((lost >= 0)),
    CONSTRAINT stock_shipments_quantity_check CHECK ((quantity > 0)),
    CONSTRAINT stock_shipments_received_check CHECK ((received >= 0)),
    CONSTRAINT stock_shipments_reference_check CHECK (((char_length(reference) >= 1) AND (char_length(reference) <= 120) AND (reference = btrim(reference)) AND (reference !~ '[[:cntrl:]]'::text))),
    CONSTRAINT stock_shipments_returned_check CHECK ((returned >= 0))
);

-- +goose StatementBegin
CREATE FUNCTION inventory.shipment_json(s inventory.stock_shipments) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('id',s.id,'storeId',s.store_id,'itemId',s.offer_id,'stockId',s.stock_id,
 'branchId',s.branch_id,'unit',s.unit,'reference',s.reference,'quantity',s.quantity,
 'received',s.received,'returned',s.returned,'lost',s.lost);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.shipment_page(subject uuid, target_store bigint, target_offer bigint, before_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE boundary inventory.stock_shipments%ROWTYPE; result jsonb;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS
 (SELECT FROM catalog.store_items WHERE id=target_offer AND store_id=target_store) THEN RETURN '404'::jsonb; END IF;
 IF before_id IS NOT NULL THEN
  SELECT * INTO boundary FROM inventory.stock_shipments WHERE id=before_id AND store_id=target_store AND offer_id=target_offer;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 END IF;
 SELECT coalesce(jsonb_agg(inventory.shipment_json(p::inventory.stock_shipments) ORDER BY p.created_at DESC,p.id DESC),'[]'::jsonb) INTO result
 FROM (SELECT * FROM inventory.stock_shipments s WHERE s.store_id=target_store AND s.offer_id=target_offer
  AND (before_id IS NULL OR (s.created_at,s.id)<(boundary.created_at,boundary.id))
  ORDER BY s.created_at DESC,s.id DESC LIMIT 100) p;
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.shipment_stock_lots() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE s inventory.stock_shipments%ROWTYPE; action text; units integer; original integer;
 lots jsonb; entry jsonb; balance record; remaining integer; take integer; destination uuid;
BEGIN
 SELECT * INTO STRICT s FROM inventory.stock_shipments WHERE id=NEW.shipment_id;
 action:=NEW.intent->>'action'; units:=(NEW.intent->>'units')::integer;
 IF action='dispatch' THEN
  SELECT available_qty INTO STRICT original FROM inventory.stock WHERE id=s.stock_id;
  lots:=inventory.take_stock_lots(s.stock_id,units,original+units,true);
  FOR entry IN SELECT value FROM jsonb_array_elements(lots) LOOP
   INSERT INTO inventory.shipment_lot_balances VALUES(s.id,(entry->>'lotId')::uuid,(entry->>'quantity')::integer);
  END LOOP;
 ELSE
  IF action='return' THEN destination:=s.stock_id;
  ELSIF action='receive' THEN
   SELECT id INTO STRICT destination FROM inventory.stock WHERE parent_stock_id=s.stock_id AND branch_id=s.branch_id;
  END IF;
  remaining:=units; lots:='[]'::jsonb;
  IF coalesce((NEW.intent->>'untracked')::boolean,false) THEN RETURN NEW; END IF;
  FOR balance IN SELECT b.lot_id,b.quantity FROM inventory.shipment_lot_balances b
   JOIN inventory.stock_lots l ON l.id=b.lot_id WHERE b.shipment_id=s.id AND b.quantity>0
    AND (NOT (NEW.intent ? 'lotId') OR b.lot_id=(NEW.intent->>'lotId')::uuid)
   ORDER BY l.expires_on ASC NULLS LAST,l.id
  LOOP
   EXIT WHEN remaining=0;
   take:=least(remaining,balance.quantity);
   UPDATE inventory.shipment_lot_balances SET quantity=quantity-take
    WHERE shipment_id=s.id AND lot_id=balance.lot_id;
   lots:=lots||jsonb_build_array(jsonb_build_object('lotId',balance.lot_id,'quantity',take));
   remaining:=remaining-take;
  END LOOP;
  IF destination IS NOT NULL THEN PERFORM inventory.put_stock_lots(destination,lots); END IF;
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.stock_in_delivery_custody(stock uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT EXISTS(SELECT FROM inventory.reservations r JOIN fulfillment.deliveries d ON d.order_id=r.order_id
  WHERE r.stock_id=stock AND r.state='held' AND d.stage IN ('picked_up','delivered'));
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.stock_movements_page(target_stock uuid, before_id bigint) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
      'movements',coalesce(jsonb_agg(row_data ORDER BY id DESC) FILTER (WHERE n<=20),'[]'::jsonb),
      'more',count(*)>20)
    FROM (
      SELECT m.id,row_number() OVER(ORDER BY m.id DESC) AS n,
        jsonb_build_object('id',m.id::text,'orderId',m.order_id,'kind',m.kind,'origin',m.origin,
          'previousUnit',m.previous_unit,'unit',m.unit,'availableBefore',m.available_before,
          'availableAfter',m.available_after,'quantity',m.quantity,'recordedAt',m.recorded_at) AS row_data
      FROM inventory.movements m WHERE m.stock_id=target_stock AND m.id<=coalesce(before_id-1,9223372036854775807::bigint)
      ORDER BY m.id DESC LIMIT 21
    ) recent;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.stock_reservations_page(target_stock uuid, before_at timestamp with time zone, before_order bigint) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object(
      'reservations',coalesce(jsonb_agg(row_data ORDER BY recorded_at DESC,order_id DESC) FILTER (WHERE n<=20),'[]'::jsonb),
      'more',count(*)>20)
    FROM (
      SELECT r.recorded_at,r.order_id,row_number() OVER (ORDER BY r.recorded_at DESC,r.order_id DESC) AS n,
        jsonb_build_object('orderId',r.order_id,'quantity',r.quantity,'unit',r.unit,
          'state',r.state,'origin',r.origin,'recordedAt',r.recorded_at,'resolvedAt',r.resolved_at) AS row_data
      FROM inventory.reservations r
      WHERE r.stock_id=target_stock
        AND (r.recorded_at,r.order_id)<=(coalesce(before_at,'infinity'::timestamptz),coalesce(before_order-1,9223372036854775807::bigint))
      ORDER BY r.recorded_at DESC,r.order_id DESC LIMIT 21
    ) recent;
$$;
-- +goose StatementEnd

CREATE TABLE inventory.suppliers (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    request_id uuid NOT NULL,
    actor_id bigint NOT NULL,
    store_id bigint NOT NULL,
    name text NOT NULL,
    active boolean DEFAULT true NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    CONSTRAINT suppliers_name_check CHECK (((char_length(name) >= 1) AND (char_length(name) <= 120) AND (name = btrim(name)) AND (name !~ '[[:cntrl:]]'::text))),
    CONSTRAINT suppliers_revision_check CHECK ((revision > 0))
);

-- +goose StatementBegin
CREATE FUNCTION inventory.supplier_json(s inventory.suppliers) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('id',s.id,'storeId',s.store_id,'requestId',s.request_id,'name',s.name,
  'active',s.active,'revision',s.revision::text);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.supplier_page(subject uuid, target_store bigint, after_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 RETURN coalesce((SELECT jsonb_agg(inventory.supplier_json(s::inventory.suppliers) ORDER BY s.id)
  FROM (SELECT * FROM inventory.suppliers WHERE store_id=target_store AND (after_id IS NULL OR id>after_id)
   ORDER BY id LIMIT 100) s),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.take_stock_lots(stock uuid, units integer, original integer, allow_expired boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE entry record; tracked bigint; untracked bigint; remaining integer:=units; take integer; result jsonb:='[]'::jsonb; today date:=timezone('Asia/Aden',clock_timestamp())::date;
BEGIN
 SELECT coalesce(sum(b.quantity::bigint),0) INTO tracked FROM inventory.stock_lot_balances b WHERE b.stock_id=stock;
 IF units<1 OR original<0 OR tracked>original THEN RAISE EXCEPTION 'inconsistent lot balance' USING ERRCODE='40001'; END IF;
 untracked:=original-tracked;
 FOR entry IN SELECT b.lot_id,b.quantity,l.expires_on FROM inventory.stock_lot_balances b
  JOIN inventory.stock_lots l ON l.id=b.lot_id WHERE b.stock_id=stock AND b.quantity>0
   AND (allow_expired OR l.expires_on IS NULL OR l.expires_on>=today)
  ORDER BY coalesce(l.expires_on<today,false),l.expires_on ASC NULLS LAST,l.id
 LOOP
  EXIT WHEN remaining=0;
  -- Untracked stock is saleable under the existing stock model. Use it
  -- before moving expired lots, while retaining tracked FEFO priority.
  IF entry.expires_on<today AND untracked>0 THEN
   remaining:=greatest(0,remaining-untracked);
   untracked:=0;
   EXIT WHEN remaining=0;
  END IF;
  take:=least(remaining,entry.quantity);
  UPDATE inventory.stock_lot_balances SET quantity=quantity-take WHERE stock_id=stock AND lot_id=entry.lot_id;
  result:=result||jsonb_build_array(jsonb_build_object('lotId',entry.lot_id,'quantity',take));
  remaining:=remaining-take;
 END LOOP;
 IF remaining>untracked THEN RAISE EXCEPTION 'insufficient eligible stock' USING ERRCODE='40001'; END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.transfer_branch_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, branch uuid, flow text, units integer, expected bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.transfer_branch_stock_legacy(subject,target_store,target_offer,request_key,branch,flow,units,expected);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.transfer_branch_stock_legacy(subject uuid, target_store bigint, target_offer bigint, request_key uuid, branch uuid, flow text, units integer, expected bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; unlocated inventory.stock%ROWTYPE; located inventory.stock%ROWTYPE;
    old_transfer inventory.branch_transfers%ROWTYPE; branch_enabled boolean; dest_name text;
    current_revision bigint; central_after bigint; branch_after bigint; receipt jsonb;
BEGIN
    IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000' OR branch IS NULL
        OR flow IS NULL OR flow NOT IN ('to_branch','from_branch') OR units IS NULL OR units<1 OR expected IS NULL OR expected<1
    THEN RETURN '400'::jsonb; END IF;

    SELECT m.person_id INTO actor FROM merchants.store_owners o
    JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id
    JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
    WHERE o.store_id=target_store AND l.provider_subject=subject FOR SHARE OF o,m,l,g;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    SELECT s.* INTO unlocated FROM inventory.stock s
    JOIN catalog.store_items i ON i.stock_id=s.id
    WHERE i.store_id=target_store AND i.id=target_offer AND s.branch_id IS NULL FOR UPDATE OF s;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    SELECT * INTO old_transfer FROM inventory.branch_transfers WHERE request_id=request_key;
    IF FOUND THEN
        IF (old_transfer.actor_id,old_transfer.store_id,old_transfer.offer_id,old_transfer.branch_id,
            old_transfer.direction,old_transfer.quantity,old_transfer.expected_revision)
           =(actor,target_store,target_offer,branch,flow,units,expected) THEN RETURN old_transfer.receipt; END IF;
        RETURN '409'::jsonb;
    END IF;
    SELECT revision INTO STRICT current_revision FROM catalog.store_items WHERE store_id=target_store AND id=target_offer;
    IF current_revision<>expected OR EXISTS (SELECT FROM catalog.store_items
        WHERE stock_id=unlocated.id AND revision=9223372036854775807)
    THEN RETURN '409'::jsonb; END IF;

    SELECT enabled,name INTO branch_enabled,dest_name FROM merchants.store_branches
    WHERE store_id=target_store AND id=branch FOR SHARE;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
    SELECT * INTO located FROM inventory.stock WHERE parent_stock_id=unlocated.id AND branch_id=branch FOR UPDATE;
    IF flow='to_branch' THEN
        IF NOT branch_enabled THEN RETURN '409'::jsonb; END IF;
        central_after:=unlocated.available_qty::bigint-units;
        branch_after:=coalesce(located.available_qty,0)::bigint+units;
    ELSE
        central_after:=unlocated.available_qty::bigint+units;
        branch_after:=coalesce(located.available_qty,0)::bigint-units;
    END IF;
    IF central_after NOT BETWEEN 0 AND 2147483647 OR branch_after NOT BETWEEN 0 AND 2147483647
    THEN RETURN '409'::jsonb; END IF;

    IF located.id IS NULL THEN
        INSERT INTO inventory.stock(sku_id,unit,available_qty,parent_stock_id,branch_store_id,branch_id)
        VALUES(unlocated.sku_id,unlocated.unit,0,unlocated.id,target_store,branch)
        RETURNING * INTO located;
        INSERT INTO inventory.movements(stock_id,kind,origin,unit,available_after)
        VALUES(located.id,'opening','native',unlocated.unit,0);
    END IF;
    receipt:=jsonb_build_object('requestId',request_key,'storeId',target_store,'itemId',target_offer,
        'stockId',unlocated.id,'branchId',branch,'branchName',dest_name,'direction',flow,'quantity',units,
        'unit',unlocated.unit,'availableAfter',central_after,'branchAvailableAfter',branch_after,
        'revision',(current_revision+1)::text);
    INSERT INTO inventory.branch_transfers(request_id,actor_id,store_id,offer_id,stock_id,branch_stock_id,
        branch_id,direction,quantity,expected_revision,receipt)
    VALUES(request_key,actor,target_store,target_offer,unlocated.id,located.id,branch,flow,units,expected,receipt);

    UPDATE inventory.stock SET available_qty=central_after WHERE id=unlocated.id;
    UPDATE inventory.stock SET available_qty=branch_after WHERE id=located.id;
    INSERT INTO inventory.movements(stock_id,kind,origin,previous_unit,unit,available_before,available_after,quantity,transfer_id)
    VALUES(unlocated.id,CASE WHEN flow='to_branch' THEN 'transfer_out' ELSE 'transfer_in' END,
      'native',unlocated.unit,unlocated.unit,unlocated.available_qty,central_after,units,request_key),
          (located.id,CASE WHEN flow='to_branch' THEN 'transfer_in' ELSE 'transfer_out' END,
      'native',located.unit,located.unit,located.available_qty,branch_after,units,request_key);
    PERFORM catalog.bump_stock_offer_revisions(unlocated.id);
    RETURN receipt;
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.transfer_measured_branch_stock(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, branch uuid, flow text, units integer, expected bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
BEGIN
 IF NOT EXISTS(SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
   WHERE i.store_id=target_store AND i.id=target_offer AND v.kind=$4) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.transfer_branch_stock_legacy(subject,target_store,target_offer,request_key,branch,flow,units,expected);
END;
$_$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.transfer_stock_lots() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE t inventory.branch_transfers%ROWTYPE; destination uuid; lots jsonb;
BEGIN
 IF NEW.kind<>'transfer_out' OR NEW.transfer_id IS NULL THEN RETURN NEW; END IF;
 SELECT * INTO STRICT t FROM inventory.branch_transfers WHERE request_id=NEW.transfer_id;
 destination:=CASE WHEN t.direction='to_branch' THEN t.branch_stock_id ELSE t.stock_id END;
 lots:=inventory.take_stock_lots(NEW.stock_id,NEW.quantity,NEW.available_before,true);
 PERFORM inventory.put_stock_lots(destination,lots);
 RETURN NEW;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.validate_variable_sale_unit() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF NOT EXISTS (SELECT FROM inventory.stock s WHERE s.id=NEW.stock_id
   AND s.parent_stock_id IS NULL AND s.unit=inventory.measured_base_unit(NEW.kind))
   OR EXISTS (SELECT FROM inventory.fixed_sale_packs WHERE stock_id=NEW.stock_id)
 THEN RAISE EXCEPTION 'Invalid variable stock identity' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
