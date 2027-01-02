-- +goose Up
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
