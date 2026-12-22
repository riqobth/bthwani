-- +goose Up
CREATE TABLE inventory.lot_counts (
 request_id uuid PRIMARY KEY, actor_id bigint NOT NULL REFERENCES identity.people(id),
 store_id bigint NOT NULL, offer_id bigint NOT NULL REFERENCES catalog.store_items(id),
 stock_id uuid NOT NULL REFERENCES inventory.stock(id), lot_id uuid REFERENCES inventory.stock_lots(id),
 expected_movement bigint NOT NULL REFERENCES inventory.movements(id),
 physical_qty integer NOT NULL CHECK(physical_qty>=0), receipt jsonb NOT NULL,
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
REVOKE ALL ON inventory.lot_counts FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.count_lot_quantities(stock uuid,lot uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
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
CREATE FUNCTION inventory.stock_in_delivery_custody(stock uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT EXISTS(SELECT FROM inventory.reservations r JOIN fulfillment.deliveries d ON d.order_id=r.order_id
  WHERE r.stock_id=stock AND r.state='held' AND d.stage IN ('picked_up','delivered'));
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.has_counted_lots(stock uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT EXISTS(SELECT FROM inventory.stock_lot_balances WHERE stock_id=stock AND quantity>0)
 OR EXISTS(SELECT FROM inventory.reservations r JOIN inventory.reservation_lot_allocations a USING(order_id,stock_id)
  WHERE r.stock_id=stock AND r.state='held' AND jsonb_array_length(a.lots)>0);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.lock_delivery_stock_for_count() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
CREATE TRIGGER lock_delivery_stock_for_count BEFORE UPDATE OF stage ON fulfillment.deliveries
 FOR EACH ROW EXECUTE FUNCTION inventory.lock_delivery_stock_for_count();

-- +goose StatementBegin
CREATE FUNCTION inventory.count_stock_lot(subject uuid,target_store bigint,target_offer bigint,
 request_key uuid,target_stock uuid,lot uuid,expected bigint,physical integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
CREATE FUNCTION inventory.owner_lot_count_page(subject uuid,target_store bigint,target_offer bigint,
 target_stock uuid,after_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
CREATE OR REPLACE FUNCTION inventory.recount_available(target_stock uuid,stock_unit text,new_quantity integer)
RETURNS void LANGUAGE plpgsql SET search_path=pg_catalog AS $$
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
CREATE OR REPLACE FUNCTION inventory.count_central_stock(subject uuid,target_store bigint,target_offer bigint,
 request_key uuid,target_stock uuid,expected_movement bigint,physical integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
CREATE OR REPLACE FUNCTION inventory.count_branch_stock(subject uuid,target_store bigint,target_offer bigint,
 request_key uuid,target_stock uuid,branch uuid,expected_movement bigint,physical integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
CREATE OR REPLACE FUNCTION inventory.adjust_stock_lot(subject uuid,target_store bigint,target_offer bigint,request_key uuid,
 target_stock uuid,target_lot uuid,expected integer,units integer,reason text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
CREATE OR REPLACE FUNCTION catalog.update_item(
    subject uuid,
    target_store bigint,
    target_item bigint,
    expected bigint,
    item_title text,
    item_unit text,
    item_price bigint,
    item_currency text,
    item_stock integer,
    item_available boolean
)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    current_item catalog.store_items%ROWTYPE;
    current_stock integer;
    current_title text;
BEGIN
    -- Scope the initial stock lock; repeat authorization when locking the offer.
    PERFORM s.id
    FROM inventory.stock s
    JOIN catalog.store_items i ON i.stock_id=s.id
    JOIN merchants.store_owners o ON o.store_id=i.store_id
    JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id
    JOIN identity.store_access_grants g ON g.store_id=i.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
    WHERE l.provider_subject=subject AND i.store_id=target_store AND i.id=target_item
    FOR UPDATE OF s;
    IF NOT FOUND THEN RETURN 0; END IF;
    SELECT i.* INTO current_item
    FROM catalog.store_items i
    JOIN merchants.store_owners o ON o.store_id = i.store_id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id
    JOIN identity.store_access_grants g ON g.store_id = i.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
    WHERE l.provider_subject = subject AND i.store_id = target_store AND i.id = target_item
    FOR UPDATE OF i;
    IF NOT FOUND THEN RETURN 0; END IF;

    SELECT available_qty INTO STRICT current_stock FROM inventory.stock WHERE id = current_item.stock_id;
    SELECT p.title INTO STRICT current_title
    FROM catalog.store_items i
    JOIN catalog.store_skus k ON k.id = i.sku_id AND k.store_id = i.store_id
    JOIN catalog.variants v ON v.id = k.variant_id AND v.store_id = k.store_id
    JOIN catalog.effective_products p ON p.id = v.product_id AND p.store_id = v.store_id
    WHERE i.id = target_item;
    IF item_title<>current_title
    THEN RETURN -1; END IF;
    IF current_item.revision <> expected THEN
        IF current_item.revision - 1 = expected AND
           (current_title, current_item.unit, current_item.price_minor, current_item.currency, current_stock, current_item.available)
            = (item_title, item_unit, item_price, item_currency, item_stock, item_available)
        THEN
            RETURN current_item.revision;
        END IF;
        RETURN -1;
    END IF;

    IF (item_unit,item_stock) IS DISTINCT FROM (current_item.unit,current_stock)
       AND (inventory.has_counted_lots(current_item.stock_id) OR inventory.stock_in_delivery_custody(current_item.stock_id))
    THEN RETURN -1; END IF;

    -- A shared stock's unit cannot be changed by a single offer editor.
    IF item_unit <> current_item.unit THEN
        IF EXISTS (SELECT FROM catalog.store_items WHERE stock_id=current_item.stock_id AND id<>target_item)
           OR EXISTS (SELECT FROM inventory.stock WHERE parent_stock_id=current_item.stock_id)
           OR EXISTS (SELECT FROM inventory.reservations WHERE stock_id=current_item.stock_id AND state='held')
        THEN RETURN -1; END IF;
    END IF;
    UPDATE catalog.store_items
    SET unit = item_unit,
        price_minor = item_price,
        currency = item_currency,
        available = item_available
    WHERE id = target_item;
    PERFORM inventory.recount_available(current_item.stock_id, item_unit, item_stock);
    PERFORM catalog.bump_stock_offer_revisions(current_item.stock_id);
    RETURN expected + 1;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.fence_changed_reservation_lots() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
CREATE TRIGGER fence_changed_reservation_lots AFTER UPDATE OF lots ON inventory.reservation_lot_allocations
 FOR EACH ROW EXECUTE FUNCTION inventory.fence_changed_reservation_lots();

REVOKE ALL ON FUNCTION inventory.count_lot_quantities(uuid,uuid),inventory.stock_in_delivery_custody(uuid),
 inventory.has_counted_lots(uuid),inventory.lock_delivery_stock_for_count(),inventory.fence_changed_reservation_lots(),
 inventory.count_stock_lot(uuid,bigint,bigint,uuid,uuid,uuid,bigint,integer),
 inventory.owner_lot_count_page(uuid,bigint,bigint,uuid,uuid) FROM PUBLIC,scope_runtime;
GRANT EXECUTE ON FUNCTION inventory.count_stock_lot(uuid,bigint,bigint,uuid,uuid,uuid,bigint,integer),
 inventory.owner_lot_count_page(uuid,bigint,bigint,uuid,uuid) TO scope_runtime;
-- +goose Down
-- Preserve lot count evidence and movement revisions through forward recovery.
