-- +goose Up
CREATE TABLE inventory.expired_hold_replacements (
 order_id bigint NOT NULL REFERENCES commerce.orders(id),
 expected_revision bigint NOT NULL,
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 allocations jsonb NOT NULL CHECK(jsonb_typeof(allocations)='array'),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(order_id,expected_revision)
);
REVOKE ALL ON inventory.expired_hold_replacements FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.has_expired_order_lots(target_order bigint)
RETURNS boolean LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $$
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

-- The caller holds the order lock and has checked the active Store owner.
-- +goose StatementBegin
CREATE FUNCTION inventory.replace_expired_order_lots(target_order bigint,expected bigint,actor bigint)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
CREATE OR REPLACE FUNCTION commerce.transition_store_order(subject uuid,target_store bigint,target_order bigint,expected bigint,action text)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result bigint; needs_pickup boolean; blocked_delivery boolean; ord commerce.orders%ROWTYPE; actor bigint;
BEGIN
 IF action='replace_expired_lots' THEN
  actor:=inventory.purchase_actor(subject,target_store);
  IF actor IS NULL THEN RETURN 0; END IF;
  SELECT * INTO ord FROM commerce.orders WHERE id=target_order AND store_id=target_store FOR UPDATE;
  IF NOT FOUND THEN RETURN 0; END IF;
  IF expected IS NULL THEN RETURN -1; END IF;
  IF ord.revision<>expected THEN
   IF ord.revision-1=expected AND EXISTS(SELECT FROM inventory.expired_hold_replacements
      WHERE order_id=target_order AND expected_revision=expected AND actor_id=actor)
   THEN RETURN ord.revision; END IF;
   RETURN -1;
  END IF;
  IF ord.status NOT IN ('pending','accepted','ready') OR ord.revision=9223372036854775807 OR
   EXISTS(SELECT FROM fulfillment.deliveries WHERE order_id=target_order AND stage NOT IN ('withdrawn','offered'))
  THEN RETURN -1; END IF;
  IF NOT inventory.replace_expired_order_lots(target_order,expected,actor) THEN RETURN -1; END IF;
  UPDATE commerce.orders SET revision=revision+1 WHERE id=target_order;
  RETURN expected+1;
 END IF;
 IF action IN ('mark_ready','complete') THEN
  -- Authorize before reporting stock conflicts. Replays still use the original transition.
  SELECT o.* INTO ord FROM commerce.orders o
   JOIN merchants.store_owners so ON so.store_id=o.store_id
   JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
   JOIN identity.identity_links l ON l.person_id=m.person_id AND l.provider_subject=subject
   JOIN identity.store_access_grants g ON g.store_id=o.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
   WHERE o.id=target_order AND o.store_id=target_store FOR UPDATE OF o;
  IF NOT FOUND THEN RETURN 0; END IF;
  IF ord.revision=expected AND inventory.has_expired_order_lots(target_order) THEN RETURN -1; END IF;
 END IF;
 IF action IN ('authorize','reoffer') THEN
  RETURN fulfillment.transition(subject,target_order,expected,action,target_store);
 END IF;
 IF action='complete' THEN
  SELECT o.status='ready' AND o.total_minor>0 AND o.handover_method IS NULL,
         o.handover_method='delivery'
  INTO needs_pickup,blocked_delivery
  FROM commerce.orders o JOIN commerce.store_orders s ON s.id=o.id
  WHERE o.id=target_order AND s.store_id=target_store AND s.provider_subject=subject FOR UPDATE OF o;
  IF NOT FOUND THEN RETURN 0; END IF;
  IF blocked_delivery THEN RETURN -1; END IF;
  IF needs_pickup THEN
   PERFORM 1 FROM merchants.store_availability WHERE store_id=target_store AND pickup_enabled FOR SHARE;
   IF NOT FOUND THEN RETURN -1; END IF;
  END IF;
  IF EXISTS(SELECT FROM fulfillment.deliveries WHERE order_id=target_order AND stage NOT IN ('withdrawn','offered')) THEN RETURN -1; END IF;
 END IF;
 result:=commerce.apply_store_transition(subject,target_store,target_order,expected,action);
 IF result>0 AND action='reject' THEN PERFORM finance.release_if_held(subject,target_order); END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- Check at physical handover. Subsequent delivery and settlement remain possible.
-- +goose StatementBegin
CREATE FUNCTION inventory.guard_expired_delivery_pickup() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF NEW.stage='picked_up' AND OLD.stage IS DISTINCT FROM NEW.stage
    AND inventory.has_expired_order_lots(NEW.order_id) THEN
  RAISE EXCEPTION 'Expired held lots require replacement before pickup' USING ERRCODE='P0421';
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
CREATE TRIGGER guard_expired_delivery_pickup BEFORE UPDATE OF stage ON fulfillment.deliveries
 FOR EACH ROW EXECUTE FUNCTION inventory.guard_expired_delivery_pickup();
REVOKE ALL ON FUNCTION inventory.has_expired_order_lots(bigint),
 inventory.replace_expired_order_lots(bigint,bigint,bigint),inventory.guard_expired_delivery_pickup() FROM PUBLIC,scope_runtime;

-- +goose Down
-- Preserve replacement evidence through forward recovery.
