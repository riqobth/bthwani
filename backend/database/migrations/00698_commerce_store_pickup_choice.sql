-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.create_order_with_tender_internal(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, tender text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result bigint; mode text; existing boolean;
BEGIN
    IF tender IS NULL OR tender NOT IN ('','wallet','cash') THEN RETURN -2; END IF;
    -- The wrapped order, stock and coupon writes roll back together on mismatch.
    existing := commerce.customer_order_request(subject,request_key)>0;
    result := commerce.create_order_with_coupon(subject,target_store,request_key,item_ids,quantities,
        handover_method,service_area_id,delivery_address,recipient_name,requested_source,
        pickup_branch,pickup_revision,coupon_code);
    IF result<=0 THEN RETURN result; END IF;
    -- A coupon can reduce the captured total to zero after the initial stock
    -- calculation. Roll back the order, reservation and redemption together.
    IF handover_method='delivery' AND EXISTS (
        SELECT FROM commerce.orders WHERE id=result AND total_minor=0
    ) THEN RAISE EXCEPTION 'Delivery requires a positive payable total' USING ERRCODE='BT002'; END IF;
    SELECT coalesce(v.payment_mode,'wallet') INTO mode FROM finance.order_commission_terms t
    LEFT JOIN finance.store_agreement_versions v ON v.id=t.agreement_version_id WHERE t.order_id=result;
    -- Store cash collection is restricted to pickup. It must never enter
    -- the platform Captain custody and settlement path.
    IF EXISTS (
      SELECT FROM finance.order_commission_terms t
      JOIN finance.store_agreement_versions v ON v.id=t.agreement_version_id
      JOIN commerce.orders o ON o.id=t.order_id
      WHERE t.order_id=result AND v.collector='store'
        AND (o.handover_method IS DISTINCT FROM 'pickup' OR
          NOT (finance.agreement_allows_tender(v.payment_mode,tender) OR (tender='' AND o.total_minor=0)))
    ) THEN RAISE EXCEPTION 'Store collection requires pickup cash' USING ERRCODE='BT002'; END IF;
    -- An omitted choice is valid only when the captured terms offer one mode.
    -- Check after capturing terms so a concurrent agreement change cannot select
    -- a payment method on the Customer's behalf.
    IF tender='' THEN
        IF mode='choice' AND EXISTS (SELECT FROM commerce.orders WHERE id=result AND total_minor>0)
        THEN RAISE EXCEPTION 'Payment choice required' USING ERRCODE='BT002'; END IF;
        tender:='wallet';
    END IF;
    IF mode IS NULL OR (NOT finance.agreement_allows_tender(mode,tender) AND NOT (
        tender='wallet' AND EXISTS (SELECT FROM commerce.orders WHERE id=result AND total_minor=0)
    )) THEN
        RAISE EXCEPTION 'Tender does not match captured terms' USING ERRCODE='BT002';
    END IF;
    IF tender='cash' AND EXISTS(SELECT FROM finance.platform_offer_allocations WHERE order_id=result) THEN
        RAISE EXCEPTION 'Platform-funded offers require wallet pickup' USING ERRCODE='BT002';
    END IF;
    IF tender='cash' THEN
        IF NOT EXISTS (SELECT FROM commerce.orders o
          JOIN finance.order_commission_terms t ON t.order_id=o.id
          JOIN finance.store_agreement_versions v ON v.id=t.agreement_version_id
          WHERE o.id=result AND o.total_minor>0 AND
            ((o.handover_method='delivery' AND o.delivery_source='bthwani' AND v.collector='platform')
             OR (o.handover_method='pickup' AND v.collector='store' AND finance.agreement_allows_tender(v.payment_mode,'cash'))))
        THEN RAISE EXCEPTION 'Cash collector does not match handover' USING ERRCODE='BT002'; END IF;
        IF existing AND NOT EXISTS (SELECT FROM finance.order_tenders s WHERE s.order_id=result AND s.mode='cash') THEN
            RAISE EXCEPTION 'Missing original cash selection' USING ERRCODE='BT002';
        END IF;
        IF NOT existing THEN PERFORM finance.record_order_tender(result,'cash',NULL,NULL,NULL); END IF;
    ELSIF EXISTS (SELECT FROM finance.order_tenders WHERE order_id=result) THEN
        RAISE EXCEPTION 'Conflicting tender' USING ERRCODE='BT002';
    END IF;
    RETURN result;
EXCEPTION WHEN SQLSTATE 'BT002' THEN RETURN -1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_order_with_tender_internal(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, tender text) FROM PUBLIC;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.create_order_with_mixed_tender(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, risk_confirmed boolean, lat double precision, lon double precision, saved_address bigint, wallet_minor bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE person bigint; existing bigint; result bigint; ord commerce.orders%ROWTYPE;
  split finance.order_tender_splits%ROWTYPE; mode text; qualification jsonb; required boolean;
  old_address bigint;
BEGIN
  IF NOT coalesce(((handover_method='delivery' AND requested_source='bthwani' AND pickup_branch IS NULL AND pickup_revision IS NULL)
    OR (handover_method='pickup' AND requested_source IS NULL AND service_area_id IS NULL
      AND delivery_address IS NULL AND recipient_name IS NULL AND lat IS NULL AND lon IS NULL AND saved_address IS NULL)),false)
    OR handover_method IS NULL OR wallet_minor IS NULL
    OR wallet_minor NOT BETWEEN 1 AND 9007199254740991
    OR (lat IS NULL)<>(lon IS NULL) OR (lat IS NOT NULL AND NOT (lat BETWEEN -90 AND 90 AND lon BETWEEN -180 AND 180))
    OR (saved_address IS NOT NULL AND saved_address NOT BETWEEN 1 AND 9007199254740991)
  THEN RETURN -2; END IF;
  SELECT l.person_id INTO person FROM identity.identity_links l JOIN identity.people p ON p.id=l.person_id
    WHERE l.provider_subject=subject FOR UPDATE OF p FOR SHARE OF l;
  IF NOT FOUND THEN RETURN -4; END IF;
  existing:=commerce.customer_order_request(subject,request_key);
  IF existing>0 THEN
    SELECT * INTO split FROM finance.order_tender_splits WHERE order_id=existing;
    IF NOT FOUND OR split.wallet_minor<>wallet_minor OR coalesce(risk_confirmed,false) IS DISTINCT FROM
      EXISTS (SELECT FROM commerce.cash_order_confirmations WHERE order_id=existing)
    THEN RETURN -1; END IF;
    SELECT * INTO ord FROM commerce.orders WHERE id=existing;
    SELECT address_id INTO old_address FROM commerce.order_saved_addresses WHERE order_id=existing;
    IF ord.delivery_latitude IS DISTINCT FROM lat OR ord.delivery_longitude IS DISTINCT FROM lon
      OR old_address IS DISTINCT FROM saved_address THEN RETURN -1; END IF;
  ELSE
    qualification:=commerce.customer_order_qualification(subject);
    IF qualification IS NULL THEN RETURN -4; END IF;
    required:=(qualification->>'verifiedSuccessfulOrderCount')::integer<3;
    IF required AND risk_confirmed IS NOT TRUE THEN RETURN -5; END IF;
    IF saved_address IS NOT NULL THEN
      PERFORM 1 FROM geography.customer_addresses a WHERE a.id=saved_address AND a.person_id=person
        AND a.service_area_id=create_order_with_mixed_tender.service_area_id AND a.address=delivery_address AND a.recipient_name=create_order_with_mixed_tender.recipient_name
        AND a.latitude IS NOT DISTINCT FROM lat AND a.longitude IS NOT DISTINCT FROM lon FOR SHARE;
      IF NOT FOUND THEN RETURN -1; END IF;
    END IF;
  END IF;
  result:=commerce.create_order_with_coupon(subject,target_store,request_key,item_ids,quantities,handover_method,
    service_area_id,delivery_address,recipient_name,requested_source,pickup_branch,pickup_revision,coupon_code);
  IF result<=0 THEN RETURN result; END IF;
  SELECT * INTO STRICT ord FROM commerce.orders WHERE id=result;
  SELECT v.payment_mode INTO mode FROM finance.order_commission_terms t
    JOIN finance.store_agreement_versions v ON v.id=t.agreement_version_id
    WHERE t.order_id=result AND v.scope='synthetic_preview' AND v.currency=ord.currency;
  IF EXISTS(SELECT FROM finance.platform_offer_allocations WHERE order_id=result)
    OR mode IS NULL OR NOT finance.agreement_allows_tender(mode,'mixed') OR ord.total_minor<=wallet_minor
    OR NOT EXISTS(SELECT FROM finance.order_commission_terms c JOIN finance.store_agreement_versions v ON v.id=c.agreement_version_id
      WHERE c.order_id=result AND ((ord.handover_method='delivery' AND ord.delivery_source='bthwani' AND v.collector='platform')
       OR (ord.handover_method='pickup' AND v.collector='store' AND v.payment_mode='choice' AND v.scope='synthetic_preview')))
  THEN RAISE EXCEPTION 'Invalid mixed tender' USING ERRCODE='BT003'; END IF;
  IF existing>0 THEN
    IF split.cash_minor<>ord.total_minor-wallet_minor OR split.currency<>ord.currency THEN
      RAISE EXCEPTION 'Conflicting mixed tender' USING ERRCODE='BT003'; END IF;
  ELSE
    PERFORM finance.record_order_tender(result,'mixed',wallet_minor,ord.total_minor-wallet_minor,ord.currency);
    IF risk_confirmed IS TRUE THEN
      INSERT INTO commerce.cash_order_confirmations(order_id,required_at_creation) VALUES(result,required);
    END IF;
    IF saved_address IS NOT NULL THEN
      INSERT INTO commerce.order_saved_addresses VALUES(result,saved_address);
    END IF;
    IF lat IS NOT NULL THEN
      UPDATE commerce.orders SET delivery_latitude=lat,delivery_longitude=lon WHERE id=result;
    END IF;
  END IF;
  RETURN result;
EXCEPTION WHEN SQLSTATE 'BT003' THEN RETURN -1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.create_order_with_mixed_tender(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, risk_confirmed boolean, lat double precision, lon double precision, saved_address bigint, wallet_minor bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.create_order_with_mixed_tender(subject uuid, target_store bigint, request_key uuid, item_ids bigint[], quantities integer[], handover_method text, service_area_id bigint, delivery_address text, recipient_name text, requested_source text, pickup_branch uuid, pickup_revision bigint, coupon_code text, risk_confirmed boolean, lat double precision, lon double precision, saved_address bigint, wallet_minor bigint) TO scope_runtime;
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.transition_store_order(subject uuid, target_store bigint, target_order bigint, expected bigint, action text) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result bigint; needs_pickup boolean; blocked_delivery boolean; ord commerce.orders%ROWTYPE; actor bigint;
BEGIN
 IF action IN ('accept','reject','mark_ready','complete') THEN
  IF commerce.lock_cancellation_subject(subject) IS NULL OR
     commerce.store_order_actor(subject,target_store) IS NULL THEN RETURN 0; END IF;
 END IF;
 IF action='reject' THEN RETURN commerce.cancel_order_under_policy(subject,target_order,expected,target_store); END IF;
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
  FROM commerce.orders o
  WHERE o.id=target_order AND o.store_id=target_store FOR UPDATE OF o;
  IF NOT FOUND THEN RETURN 0; END IF;
  IF blocked_delivery THEN RETURN -1; END IF;
  IF needs_pickup THEN
   PERFORM 1 FROM merchants.store_availability WHERE store_id=target_store AND pickup_enabled FOR SHARE;
   IF NOT FOUND THEN RETURN -1; END IF;
  END IF;
  IF EXISTS(SELECT FROM fulfillment.deliveries WHERE order_id=target_order AND stage NOT IN ('withdrawn','offered')) THEN RETURN -1; END IF;
 END IF;
 result:=commerce.apply_store_transition(subject,target_store,target_order,expected,action);
 IF action='complete' AND result>0 AND EXISTS (
  SELECT FROM finance.order_commission_terms c JOIN finance.store_agreement_versions v ON v.id=c.agreement_version_id
  JOIN commerce.orders o ON o.id=c.order_id JOIN finance.order_tenders tender ON tender.order_id=o.id
   WHERE o.id=target_order AND o.handover_method='pickup' AND v.collector='store' AND tender.mode IN ('cash','mixed')
   AND NOT EXISTS (SELECT FROM finance.store_pickup_cash_receipts r WHERE r.order_id=o.id)
 ) THEN
  IF finance.record_store_pickup_cash(subject,target_store,target_order,
    (SELECT request_id FROM commerce.orders WHERE id=target_order))<>target_order
  THEN RAISE EXCEPTION 'Store pickup cash confirmation failed' USING ERRCODE='23514'; END IF;
 END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.transition_store_order(subject uuid, target_store bigint, target_order bigint, expected bigint, action text) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.transition_store_order(subject uuid, target_store bigint, target_order bigint, expected bigint, action text) TO scope_runtime;

CREATE OR REPLACE VIEW commerce.customer_orders AS
 SELECT l.provider_subject,
    o.id,
    o.store_id,
    o.status,
    o.currency,
    (SELECT e.total_minor FROM commerce.effective_order_economics e WHERE e.order_id=o.id) AS total_minor,
    o.revision,
    COALESCE(d.stage, ''::text) AS delivery_status,
        CASE
            WHEN (o.total_minor = 0) THEN 'not_required'::text
            WHEN (EXISTS ( SELECT
               FROM finance.journal_entries
              WHERE (journal_entries.idempotency_key = ('order_release:'::text || (o.id)::text)))) THEN 'released'::text
            WHEN (EXISTS ( SELECT
               FROM finance.journal_entries
              WHERE (journal_entries.idempotency_key = ('order_settle:'::text || (o.id)::text)))) THEN 'settled'::text
            WHEN EXISTS (SELECT FROM finance.store_pickup_cash_receipts r WHERE r.order_id=o.id AND r.wallet_entry_id IS NOT NULL)
              THEN 'settled'::text
            WHEN EXISTS (SELECT FROM finance.store_pickup_cash_receipts r WHERE r.order_id=o.id)
              THEN 'cash_collected'::text
            WHEN (EXISTS ( SELECT
               FROM finance.cod_custody
              WHERE ((cod_custody.order_id = o.id) AND (cod_custody.status = 'handed_over'::text)))) THEN 'cash_handed_over'::text
            WHEN (EXISTS ( SELECT
               FROM finance.cod_custody
              WHERE ((cod_custody.order_id = o.id) AND (cod_custody.status = 'collected'::text)))) THEN 'cash_collected'::text
            WHEN (EXISTS ( SELECT
               FROM finance.journal_entries
              WHERE (journal_entries.idempotency_key = ('order_hold:'::text || (o.id)::text)))) THEN 'held'::text
            WHEN ((o.status = ANY (ARRAY['pending'::text, 'accepted'::text, 'ready'::text, 'completed'::text])) AND (EXISTS ( SELECT
               FROM finance.order_tenders
              WHERE ((order_tenders.order_id = o.id) AND (order_tenders.mode = 'cash'::text))))) THEN 'cash_due'::text
            ELSE 'unpaid'::text
        END AS payment_status,
    o.handover_method,
    o.delivery_service_area_id,
    o.delivery_city_name,
    o.delivery_service_area_name,
    o.delivery_address,
    o.recipient_name,
    o.delivery_source,
    pl.location AS pickup_location,
        CASE
            WHEN (r.order_id IS NOT NULL) THEN jsonb_build_object('orderId', r.order_id, 'reason', r.reason, 'submittedAt', r.submitted_at, 'acknowledgedAt', r.acknowledged_at)
            ELSE NULL::jsonb
        END AS after_delivery_review,
    ( SELECT jsonb_agg(x.detail ORDER BY x.item_id) AS jsonb_agg
           FROM commerce.return_inspection_projection x
          WHERE (x.order_id = o.id)) AS returned_items,
    o.delivery_latitude,
    o.delivery_longitude,
    ( SELECT jsonb_build_object('vehicleType', (h.snapshot ->> 'vehicle_type'::text), 'plateNumber', (h.snapshot ->> 'plate_number'::text), 'makeModel', (h.snapshot ->> 'make_model'::text), 'color', (h.snapshot ->> 'color'::text)) AS jsonb_build_object
           FROM (fulfillment.vehicle_assignment_reservations vr
             JOIN LATERAL ( SELECT vh.snapshot
                   FROM fulfillment.vehicle_registry_history vh
                  WHERE ((vh.vehicle_id = vr.vehicle_id) AND (((vh.snapshot ->> 'identity_revision'::text))::bigint = vr.identity_revision) AND (vh.recorded_at <= vr.created_at))
                  ORDER BY vh.revision DESC
                 LIMIT 1) h ON (true))
          WHERE ((vr.id = ( SELECT d2.reservation_id
                   FROM fulfillment.deliveries d2
                  WHERE (d2.order_id = o.id))) AND (vr.kind = 'store'::text) AND (vr.task_id = o.id))) AS assigned_vehicle,
    EXISTS(SELECT FROM commerce.order_item_removal_proposals p
      LEFT JOIN commerce.order_item_removal_decisions decision ON decision.proposal_id=p.id
      WHERE p.order_id=o.id AND p.expected_revision=o.revision AND decision.proposal_id IS NULL
        AND o.status IN ('accepted','ready')) AS item_removal_pending
   FROM ((((commerce.orders o
     JOIN identity.identity_links l ON ((l.person_id = o.customer_person_id)))
     LEFT JOIN fulfillment.delivery_progress d ON ((d.order_id = o.id)))
     LEFT JOIN commerce.order_pickup_locations pl ON ((pl.order_id = o.id)))
     LEFT JOIN commerce.after_delivery_reviews r ON ((r.order_id = o.id)));
