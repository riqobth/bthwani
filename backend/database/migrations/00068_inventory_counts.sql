-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION inventory.approve_measured_stock_count(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, target_stock uuid, branch uuid, lot uuid, lot_count boolean, expected bigint, physical integer, reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS(
  SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
  WHERE i.store_id=target_store AND i.id=target_offer AND v.kind=$4) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.apply_stock_count(subject,target_store,target_offer,request_key,target_stock,branch,lot,lot_count,expected,physical,reason);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.approve_measured_stock_count(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, target_stock uuid, branch uuid, lot uuid, lot_count boolean, expected bigint, physical integer, reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.approve_measured_stock_count(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, target_stock uuid, branch uuid, lot uuid, lot_count boolean, expected bigint, physical integer, reason text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.approve_stock_count(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, lot uuid, lot_count boolean, expected bigint, physical integer, reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.apply_stock_count(subject,target_store,target_offer,request_key,target_stock,branch,lot,lot_count,expected,physical,reason);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.approve_stock_count(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, lot uuid, lot_count boolean, expected bigint, physical integer, reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.approve_stock_count(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, lot uuid, lot_count boolean, expected bigint, physical integer, reason text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.apply_stock_count(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, lot uuid, lot_count boolean, expected bigint, physical integer, reason text) RETURNS jsonb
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
REVOKE ALL ON FUNCTION inventory.apply_stock_count(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, lot uuid, lot_count boolean, expected bigint, physical integer, reason text) FROM PUBLIC;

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
REVOKE ALL ON FUNCTION inventory.check_lot_recount() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.count_branch_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, expected_movement bigint, physical integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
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
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.count_branch_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, expected_movement bigint, physical integer) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.count_branch_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, expected_movement bigint, physical integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.count_central_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, expected_movement bigint, physical integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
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
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.count_central_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, expected_movement bigint, physical integer) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.count_central_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, expected_movement bigint, physical integer) TO scope_runtime;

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
REVOKE ALL ON FUNCTION inventory.count_lot_quantities(stock uuid, lot uuid) FROM PUBLIC;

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
REVOKE ALL ON FUNCTION inventory.count_stock_lot(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, lot uuid, expected bigint, physical integer) FROM PUBLIC;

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
REVOKE ALL ON FUNCTION inventory.has_counted_lots(stock uuid) FROM PUBLIC;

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
REVOKE ALL ON FUNCTION inventory.owner_count_approval_history(subject uuid, target_store bigint, target_offer bigint, target_stock uuid, before_basis bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.owner_count_approval_history(subject uuid, target_store bigint, target_offer bigint, target_stock uuid, before_basis bigint) TO scope_runtime;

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
REVOKE ALL ON FUNCTION inventory.owner_lot_count_page(subject uuid, target_store bigint, target_offer bigint, target_stock uuid, after_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.owner_lot_count_page(subject uuid, target_store bigint, target_offer bigint, target_stock uuid, after_id uuid) TO scope_runtime;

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
REVOKE ALL ON FUNCTION inventory.recount_available(target_stock uuid, stock_unit text, new_quantity integer) FROM PUBLIC;
