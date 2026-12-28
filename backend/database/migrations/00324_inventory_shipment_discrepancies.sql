-- +goose Up
SET LOCAL check_function_bodies = off;

CREATE TABLE inventory.stock_shipment_discrepancies (
    id uuid NOT NULL PRIMARY KEY,
    shipment_id uuid NOT NULL REFERENCES inventory.stock_shipments(id),
    store_id bigint NOT NULL,
    offer_id bigint NOT NULL,
    kind text NOT NULL,
    quantity integer NOT NULL,
    reason text NOT NULL,
    lot_id uuid REFERENCES inventory.stock_lots(id),
    untracked boolean DEFAULT false NOT NULL,
    status text DEFAULT 'pending_review'::text NOT NULL,
    reported_by bigint NOT NULL REFERENCES identity.people(id),
    reported_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    report_intent jsonb NOT NULL,
    report_result jsonb NOT NULL,
    review_request_id uuid UNIQUE,
    reviewed_by bigint REFERENCES identity.people(id),
    reviewed_at timestamp with time zone,
    review_note text,
    review_intent jsonb,
    review_result jsonb,
    shipment_event_id uuid REFERENCES inventory.stock_shipment_events(request_id),
    movement_id bigint REFERENCES inventory.movements(id),
    CONSTRAINT stock_shipment_discrepancies_kind_check CHECK (kind = ANY (ARRAY['short'::text, 'damaged'::text, 'over'::text])),
    CONSTRAINT stock_shipment_discrepancies_quantity_check CHECK (quantity > 0),
    CONSTRAINT stock_shipment_discrepancies_reason_check CHECK ((char_length(reason) >= 1) AND (char_length(reason) <= 240) AND (reason = btrim(reason)) AND (reason !~ '[[:cntrl:]]'::text)),
    CONSTRAINT stock_shipment_discrepancies_status_check CHECK (status = ANY (ARRAY['pending_review'::text, 'approved'::text, 'rejected'::text])),
    CONSTRAINT stock_shipment_discrepancies_review_note_check CHECK ((review_note IS NULL) OR ((char_length(review_note) >= 1) AND (char_length(review_note) <= 240) AND (review_note = btrim(review_note)) AND (review_note !~ '[[:cntrl:]]'::text))),
    CONSTRAINT stock_shipment_discrepancies_allocation_check CHECK (
        (kind = 'over'::text AND lot_id IS NULL AND NOT untracked)
        OR (kind = ANY (ARRAY['short'::text, 'damaged'::text]) AND NOT (lot_id IS NOT NULL AND untracked))
    ),
    CONSTRAINT stock_shipment_discrepancies_review_state_check CHECK (
        (status = 'pending_review'::text AND reviewed_by IS NULL AND reviewed_at IS NULL AND review_request_id IS NULL AND review_note IS NULL AND review_intent IS NULL AND review_result IS NULL AND shipment_event_id IS NULL AND movement_id IS NULL)
        OR (status = ANY (ARRAY['approved'::text, 'rejected'::text]) AND reviewed_by IS NOT NULL AND reviewed_at IS NOT NULL AND review_request_id IS NOT NULL AND review_note IS NOT NULL AND review_intent IS NOT NULL AND review_result IS NOT NULL)
    )
);

CREATE INDEX stock_shipment_discrepancies_page ON inventory.stock_shipment_discrepancies USING btree (shipment_id, reported_at DESC, id DESC);

ALTER TABLE inventory.movements
    ADD COLUMN shipment_discrepancy_id uuid REFERENCES inventory.stock_shipment_discrepancies(id),
    DROP CONSTRAINT movement_quantity_basis,
    ADD CONSTRAINT movement_quantity_basis CHECK ((((order_id IS NOT NULL) OR (transfer_id IS NOT NULL) OR (receipt_id IS NOT NULL) OR (shipment_event_id IS NOT NULL) OR (assembly_id IS NOT NULL) OR (shipment_discrepancy_id IS NOT NULL)) = (quantity IS NOT NULL))),
    DROP CONSTRAINT movement_transfer_identity,
    ADD CONSTRAINT movement_transfer_identity CHECK (((kind = ANY (ARRAY['transfer_in'::text, 'transfer_out'::text])) = ((transfer_id IS NOT NULL) OR (shipment_event_id IS NOT NULL) OR (shipment_discrepancy_id IS NOT NULL)))),
    ADD CONSTRAINT movement_discrepancy_identity CHECK (((shipment_discrepancy_id IS NULL) OR ((transfer_id IS NULL) AND (shipment_event_id IS NULL) AND (kind = 'transfer_in'::text))));

CREATE UNIQUE INDEX stock_shipment_discrepancy_one_movement
    ON inventory.movements USING btree (shipment_discrepancy_id)
    WHERE (shipment_discrepancy_id IS NOT NULL);

-- +goose StatementBegin
CREATE FUNCTION inventory.shipment_discrepancy_json(d inventory.stock_shipment_discrepancies) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object(
  'id', d.id,
  'shipmentId', d.shipment_id,
  'storeId', d.store_id,
  'itemId', d.offer_id,
  'kind', d.kind,
  'quantity', d.quantity,
  'reason', d.reason,
  'status', d.status,
  'reportedBy', d.reported_by::text,
  'reportedAt', d.reported_at
 )
 || CASE WHEN d.lot_id IS NOT NULL THEN jsonb_build_object('lotId', d.lot_id) ELSE '{}'::jsonb END
 || CASE WHEN d.untracked THEN jsonb_build_object('untracked', true) ELSE '{}'::jsonb END
 || CASE WHEN d.reviewed_by IS NOT NULL THEN jsonb_build_object('reviewedBy', d.reviewed_by::text) ELSE '{}'::jsonb END
 || CASE WHEN d.reviewed_at IS NOT NULL THEN jsonb_build_object('reviewedAt', d.reviewed_at) ELSE '{}'::jsonb END
 || CASE WHEN d.review_note IS NOT NULL THEN jsonb_build_object('reviewNote', d.review_note) ELSE '{}'::jsonb END
 || CASE WHEN d.shipment_event_id IS NOT NULL THEN jsonb_build_object('shipmentEventId', d.shipment_event_id) ELSE '{}'::jsonb END
 || CASE WHEN d.movement_id IS NOT NULL THEN jsonb_build_object('movementId', d.movement_id::text) ELSE '{}'::jsonb END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.shipment_discrepancy_json(d inventory.stock_shipment_discrepancies) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.list_shipment_discrepancies(subject uuid, target_store bigint, target_offer bigint, shipment uuid, before_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE boundary inventory.stock_shipment_discrepancies%ROWTYPE;
BEGIN
 IF inventory.purchase_actor(subject, target_store) IS NULL OR NOT EXISTS (
  SELECT FROM inventory.stock_shipments WHERE id = shipment AND store_id = target_store AND offer_id = target_offer
 ) THEN RETURN '404'::jsonb; END IF;
 IF before_id IS NOT NULL THEN
  SELECT * INTO boundary FROM inventory.stock_shipment_discrepancies
   WHERE id = before_id AND shipment_id = shipment AND store_id = target_store AND offer_id = target_offer;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 END IF;
 RETURN coalesce((
  SELECT jsonb_agg(inventory.shipment_discrepancy_json(d::inventory.stock_shipment_discrepancies)
   ORDER BY d.reported_at DESC, d.id DESC)
  FROM (
   SELECT * FROM inventory.stock_shipment_discrepancies
    WHERE shipment_id = shipment AND store_id = target_store AND offer_id = target_offer
     AND (before_id IS NULL OR (reported_at, id) < (boundary.reported_at, boundary.id))
    ORDER BY reported_at DESC, id DESC LIMIT 100
  ) d
 ), '[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.list_shipment_discrepancies(subject uuid, target_store bigint, target_offer bigint, shipment uuid, before_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.list_shipment_discrepancies(subject uuid, target_store bigint, target_offer bigint, shipment uuid, before_id uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.report_shipment_discrepancy(subject uuid, target_store bigint, target_offer bigint, shipment uuid, request_key uuid, kind text, units integer, reason text, lot uuid, untracked boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; p inventory.stock_shipments%ROWTYPE; old inventory.stock_shipment_discrepancies%ROWTYPE;
 d inventory.stock_shipment_discrepancies%ROWTYPE; intent jsonb; result jsonb;
 remaining bigint; pending_shortage bigint; tracked bigint; kinds bigint; loose bigint; selected_qty integer;
BEGIN
 IF inventory.is_variable_offer(target_store, target_offer) THEN RETURN '404'::jsonb; END IF;
 actor := inventory.purchase_actor(subject, target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key = '00000000-0000-0000-0000-000000000000'::uuid
  OR shipment IS NULL OR shipment = '00000000-0000-0000-0000-000000000000'::uuid
  OR kind IS NULL OR kind NOT IN ('short', 'damaged', 'over')
  OR units IS NULL OR units < 1
  OR reason IS NULL OR char_length(reason) NOT BETWEEN 1 AND 240 OR reason <> btrim(reason) OR reason ~ '[[:cntrl:]]'
  OR untracked IS NULL
  OR (lot IS NOT NULL AND (lot = '00000000-0000-0000-0000-000000000000'::uuid OR untracked))
  OR (kind = 'over' AND (lot IS NOT NULL OR untracked))
 THEN RETURN '400'::jsonb; END IF;

 intent := jsonb_build_object('store', target_store, 'offer', target_offer, 'shipment', shipment,
  'kind', kind, 'units', units, 'reason', reason);
 IF lot IS NOT NULL THEN intent := intent || jsonb_build_object('lotId', lot); END IF;
 IF untracked THEN intent := intent || jsonb_build_object('untracked', true); END IF;

 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.shipment-discrepancy:' || request_key::text, 0));
 SELECT * INTO old FROM inventory.stock_shipment_discrepancies WHERE id = request_key;
 IF FOUND THEN
  IF old.reported_by = actor AND old.report_intent = intent THEN RETURN old.report_result; END IF;
  RETURN '409'::jsonb;
 END IF;

 SELECT * INTO p FROM inventory.stock_shipments
  WHERE id = shipment AND store_id = target_store AND offer_id = target_offer FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

 IF kind IN ('short', 'damaged') THEN
  remaining := p.quantity::bigint - p.received - p.returned - p.lost;
  SELECT coalesce(sum(sd.quantity::bigint), 0) INTO pending_shortage
   FROM inventory.stock_shipment_discrepancies sd
   WHERE sd.shipment_id = p.id AND sd.status = 'pending_review' AND sd.kind IN ('short', 'damaged');
  IF units > remaining - pending_shortage THEN RETURN '409'::jsonb; END IF;
  SELECT coalesce(sum(b.quantity::bigint), 0), count(*) FILTER (WHERE b.quantity > 0)
   INTO tracked, kinds FROM inventory.shipment_lot_balances b WHERE b.shipment_id = p.id;
  loose := remaining - tracked;
  IF loose < 0 THEN RETURN '409'::jsonb; END IF;
  IF lot IS NOT NULL THEN
   SELECT b.quantity INTO selected_qty FROM inventory.shipment_lot_balances b WHERE b.shipment_id = p.id AND b.lot_id = lot;
   IF NOT FOUND OR selected_qty < units THEN RETURN '409'::jsonb; END IF;
  ELSIF untracked THEN
   IF loose < units THEN RETURN '409'::jsonb; END IF;
  ELSIF kinds + (CASE WHEN loose > 0 THEN 1 ELSE 0 END) > 1 THEN
   RETURN '409'::jsonb;
  END IF;
 END IF;

 INSERT INTO inventory.stock_shipment_discrepancies(
  id, shipment_id, store_id, offer_id, kind, quantity, reason, lot_id, untracked,
  status, reported_by, report_intent, report_result
 ) VALUES (
  request_key, p.id, target_store, target_offer, kind, units, reason, lot, untracked,
  'pending_review', actor, intent, '{}'::jsonb
 ) RETURNING * INTO d;
 result := inventory.shipment_discrepancy_json(d);
 UPDATE inventory.stock_shipment_discrepancies SET report_result = result WHERE id = d.id;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.report_shipment_discrepancy(subject uuid, target_store bigint, target_offer bigint, shipment uuid, request_key uuid, kind text, units integer, reason text, lot uuid, untracked boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.report_shipment_discrepancy(subject uuid, target_store bigint, target_offer bigint, shipment uuid, request_key uuid, kind text, units integer, reason text, lot uuid, untracked boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.review_shipment_discrepancy(subject uuid, target_store bigint, target_offer bigint, shipment uuid, discrepancy_id uuid, request_key uuid, decision text, review_note text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; d inventory.stock_shipment_discrepancies%ROWTYPE; old inventory.stock_shipment_discrepancies%ROWTYPE;
 p inventory.stock_shipments%ROWTYPE; s inventory.stock%ROWTYPE; located inventory.stock%ROWTYPE;
 intent jsonb; event_intent jsonb; result jsonb; enabled boolean; remaining bigint;
 tracked bigint; kinds bigint; loose bigint; selected_qty integer;
 before_qty integer; after_qty bigint; mov_id bigint; ev_id uuid;
BEGIN
 IF inventory.is_variable_offer(target_store, target_offer) THEN RETURN '404'::jsonb; END IF;
 actor := inventory.purchase_actor(subject, target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key = '00000000-0000-0000-0000-000000000000'::uuid
  OR shipment IS NULL OR shipment = '00000000-0000-0000-0000-000000000000'::uuid
  OR discrepancy_id IS NULL OR discrepancy_id = '00000000-0000-0000-0000-000000000000'::uuid
  OR decision IS NULL OR decision NOT IN ('approve', 'reject')
  OR review_note IS NULL OR char_length(review_note) NOT BETWEEN 1 AND 240 OR review_note <> btrim(review_note) OR review_note ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;

 intent := jsonb_build_object('store', target_store, 'offer', target_offer, 'shipment', shipment,
  'discrepancyId', discrepancy_id, 'decision', decision, 'reviewNote', review_note);

 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.shipment-discrepancy-review:' || request_key::text, 0));
 SELECT * INTO old FROM inventory.stock_shipment_discrepancies WHERE review_request_id = request_key;
 IF FOUND THEN
  IF old.reviewed_by = actor AND old.review_intent = intent THEN RETURN old.review_result; END IF;
  RETURN '409'::jsonb;
 END IF;

 SELECT * INTO d FROM inventory.stock_shipment_discrepancies
  WHERE id = discrepancy_id AND shipment_id = shipment AND store_id = target_store AND offer_id = target_offer FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF d.status <> 'pending_review' THEN RETURN '409'::jsonb; END IF;

 IF decision = 'reject' THEN
  d.status := 'rejected';
  d.reviewed_by := actor;
  d.reviewed_at := clock_timestamp();
  d.review_note := review_note;
  d.review_request_id := request_key;
  d.review_intent := intent;
  result := inventory.shipment_discrepancy_json(d);
  UPDATE inventory.stock_shipment_discrepancies sd
   SET status = d.status, reviewed_by = d.reviewed_by, reviewed_at = d.reviewed_at,
       review_note = d.review_note, review_request_id = d.review_request_id,
       review_intent = d.review_intent, review_result = result
   WHERE sd.id = d.id;
  RETURN result;
 END IF;

 SELECT * INTO p FROM inventory.stock_shipments
  WHERE id = d.shipment_id AND store_id = target_store AND offer_id = target_offer FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO s FROM inventory.stock WHERE id = p.stock_id FOR UPDATE;
 IF NOT FOUND OR s.unit <> p.unit
  OR EXISTS (SELECT FROM catalog.store_items WHERE stock_id = s.id AND revision = 9223372036854775807)
 THEN RETURN '409'::jsonb; END IF;

 IF d.kind IN ('short', 'damaged') THEN
  remaining := p.quantity::bigint - p.received - p.returned - p.lost;
  IF d.quantity > remaining THEN RETURN '409'::jsonb; END IF;
  SELECT coalesce(sum(quantity::bigint), 0), count(*) FILTER (WHERE quantity > 0)
   INTO tracked, kinds FROM inventory.shipment_lot_balances WHERE shipment_id = p.id;
  loose := remaining - tracked;
  IF loose < 0 THEN RETURN '409'::jsonb; END IF;
  IF d.lot_id IS NOT NULL THEN
   SELECT quantity INTO selected_qty FROM inventory.shipment_lot_balances WHERE shipment_id = p.id AND lot_id = d.lot_id;
   IF NOT FOUND OR selected_qty < d.quantity THEN RETURN '409'::jsonb; END IF;
  ELSIF d.untracked THEN
   IF loose < d.quantity THEN RETURN '409'::jsonb; END IF;
  ELSIF kinds + (CASE WHEN loose > 0 THEN 1 ELSE 0 END) > 1 THEN
   RETURN '409'::jsonb;
  END IF;
  UPDATE inventory.stock_shipments SET lost = lost + d.quantity WHERE id = p.id RETURNING * INTO p;
  event_intent := jsonb_build_object(
   'store', target_store, 'offer', target_offer, 'shipment', p.id,
   'stock', NULL, 'branch', NULL, 'action', 'loss', 'units', d.quantity,
   'reference', left(d.kind || ': ' || d.reason, 120),
   'discrepancyId', d.id, 'discrepancyKind', d.kind
  );
  IF d.lot_id IS NOT NULL THEN event_intent := event_intent || jsonb_build_object('lotId', d.lot_id); END IF;
  IF d.untracked THEN event_intent := event_intent || jsonb_build_object('untracked', true); END IF;
  INSERT INTO inventory.stock_shipment_events(request_id, shipment_id, actor_id, intent, result)
   VALUES (request_key, p.id, actor, event_intent, inventory.shipment_json(p));
  ev_id := request_key;
 ELSE
  SELECT b.enabled INTO enabled FROM merchants.store_branches b
   WHERE b.store_id = target_store AND b.id = p.branch_id FOR SHARE;
  IF NOT FOUND OR NOT enabled THEN RETURN '409'::jsonb; END IF;
  SELECT * INTO located FROM inventory.stock
   WHERE parent_stock_id = s.id AND branch_id = p.branch_id FOR UPDATE;
  IF coalesce(located.available_qty, 0)::bigint + d.quantity > 2147483647 THEN RETURN '409'::jsonb; END IF;
  IF located.id IS NULL THEN
   INSERT INTO inventory.stock(sku_id, unit, available_qty, parent_stock_id, branch_store_id, branch_id)
    VALUES (s.sku_id, s.unit, 0, s.id, target_store, p.branch_id) RETURNING * INTO located;
   INSERT INTO inventory.movements(stock_id, kind, origin, unit, available_after)
    VALUES (located.id, 'opening', 'native', s.unit, 0);
  END IF;
  before_qty := located.available_qty;
  after_qty := located.available_qty::bigint + d.quantity;
  UPDATE inventory.stock SET available_qty = after_qty WHERE id = located.id;
  INSERT INTO inventory.movements(stock_id, kind, origin, previous_unit, unit, available_before, available_after, quantity, shipment_discrepancy_id)
   VALUES (located.id, 'transfer_in', 'native', located.unit, located.unit, before_qty, after_qty, d.quantity, d.id)
   RETURNING id INTO mov_id;
  PERFORM catalog.bump_stock_offer_revisions(s.id);
 END IF;

 d.status := 'approved';
 d.reviewed_by := actor;
 d.reviewed_at := clock_timestamp();
 d.review_note := review_note;
 d.review_request_id := request_key;
 d.review_intent := intent;
 d.shipment_event_id := ev_id;
 d.movement_id := mov_id;
 result := inventory.shipment_discrepancy_json(d);
 UPDATE inventory.stock_shipment_discrepancies
  SET status = d.status, reviewed_by = d.reviewed_by, reviewed_at = d.reviewed_at,
      review_note = d.review_note, review_request_id = d.review_request_id,
      review_intent = d.review_intent, review_result = result,
      shipment_event_id = d.shipment_event_id, movement_id = d.movement_id
  WHERE id = d.id;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.review_shipment_discrepancy(subject uuid, target_store bigint, target_offer bigint, shipment uuid, discrepancy_id uuid, request_key uuid, decision text, review_note text) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.review_shipment_discrepancy(subject uuid, target_store bigint, target_offer bigint, shipment uuid, discrepancy_id uuid, request_key uuid, decision text, review_note text) TO scope_runtime;
