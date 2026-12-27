-- +goose Up
CREATE VIEW commerce.customer_order_items AS
 SELECT l.provider_subject,
    oi.order_id,
    oi.item_id,
    oi.title,
    oi.unit,
    oi.unit_price_minor,
    oi.quantity,
    oi.line_total_minor,
        CASE
            WHEN (m.item_id IS NOT NULL) THEN jsonb_build_object('kind', m.kind, 'baseAmount', m.base_amount)
            ELSE NULL::jsonb
        END AS pack_measurement,
        CASE
            WHEN (mq.item_id IS NOT NULL) THEN jsonb_build_object('kind', mq.kind, 'baseUnit',
            CASE mq.kind
                WHEN 'mass'::text THEN 'غ'::text
                WHEN 'volume'::text THEN 'مل'::text
                WHEN 'length'::text THEN 'مم'::text
                ELSE NULL::text
            END, 'requestedBase', mq.requested_base, 'basisBase', mq.basis_base, 'rateMinor', mq.rate_minor, 'currency', mq.currency, 'offerRevision', (mq.offer_revision)::text, 'amountMinor', mq.amount_minor)
            ELSE NULL::jsonb
        END AS measured_quantity
   FROM ((((commerce.order_items oi
     JOIN commerce.orders o ON ((o.id = oi.order_id)))
     JOIN identity.identity_links l ON ((l.person_id = o.customer_person_id)))
     LEFT JOIN commerce.order_pack_measurements m ON (((m.order_id = oi.order_id) AND (m.item_id = oi.item_id))))
     LEFT JOIN commerce.order_measured_quantities mq ON (((mq.order_id = oi.order_id) AND (mq.item_id = oi.item_id))));
GRANT SELECT ON TABLE commerce.customer_order_items TO scope_runtime;

CREATE VIEW commerce.return_inspection_projection AS
 SELECT order_id,
    item_id,
    jsonb_build_object('orderId', order_id, 'itemId', item_id, 'quantity', quantity, 'receivedAt', received_at, 'condition', condition, 'inspectedAt', inspected_at) AS detail
   FROM commerce.return_inspections r;

CREATE VIEW commerce.customer_orders AS
 SELECT l.provider_subject,
    o.id,
    o.store_id,
    o.status,
    o.currency,
    o.total_minor,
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
                  WHERE (d2.order_id = o.id))) AND (vr.kind = 'store'::text) AND (vr.task_id = o.id))) AS assigned_vehicle
   FROM ((((commerce.orders o
     JOIN identity.identity_links l ON ((l.person_id = o.customer_person_id)))
     LEFT JOIN fulfillment.delivery_progress d ON ((d.order_id = o.id)))
     LEFT JOIN commerce.order_pickup_locations pl ON ((pl.order_id = o.id)))
     LEFT JOIN commerce.after_delivery_reviews r ON ((r.order_id = o.id)));
GRANT SELECT ON TABLE commerce.customer_orders TO scope_runtime;

CREATE VIEW commerce.operator_order_items AS
 SELECT oi.order_id,
    oi.item_id,
    oi.title,
    oi.unit,
    oi.unit_price_minor,
    oi.quantity,
    oi.line_total_minor,
        CASE
            WHEN (m.item_id IS NOT NULL) THEN jsonb_build_object('kind', m.kind, 'baseAmount', m.base_amount)
            ELSE NULL::jsonb
        END AS pack_measurement,
        CASE
            WHEN (mq.item_id IS NOT NULL) THEN jsonb_build_object('kind', mq.kind, 'baseUnit',
            CASE mq.kind
                WHEN 'mass'::text THEN 'غ'::text
                WHEN 'volume'::text THEN 'مل'::text
                WHEN 'length'::text THEN 'مم'::text
                ELSE NULL::text
            END, 'requestedBase', mq.requested_base, 'basisBase', mq.basis_base, 'rateMinor', mq.rate_minor, 'currency', mq.currency, 'offerRevision', (mq.offer_revision)::text, 'amountMinor', mq.amount_minor)
            ELSE NULL::jsonb
        END AS measured_quantity
   FROM ((commerce.order_items oi
     LEFT JOIN commerce.order_pack_measurements m ON (((m.order_id = oi.order_id) AND (m.item_id = oi.item_id))))
     LEFT JOIN commerce.order_measured_quantities mq ON (((mq.order_id = oi.order_id) AND (mq.item_id = oi.item_id))));
GRANT SELECT ON TABLE commerce.operator_order_items TO scope_runtime;

CREATE VIEW commerce.operator_order_monitor AS
 SELECT o.id,
    o.store_id,
    s.name AS store_name,
    o.status,
    o.currency,
    o.total_minor,
    o.revision,
    o.created_at,
    o.handover_method,
    o.delivery_source,
    d.stage AS delivery_stage,
    d.captain_id
   FROM ((commerce.orders o
     JOIN merchants.stores s ON ((s.id = o.store_id)))
     LEFT JOIN fulfillment.operator_delivery_monitor d ON ((d.order_id = o.id)));
GRANT SELECT ON TABLE commerce.operator_order_monitor TO scope_runtime;

CREATE VIEW commerce.refund_inspection_facts AS
 SELECT order_id,
    item_id,
    quantity,
    condition,
    inspected_at
   FROM commerce.return_inspections;

CREATE VIEW commerce.refund_line_facts AS
 SELECT order_id,
    item_id,
    unit_price_minor,
    quantity,
    line_total_minor
   FROM commerce.order_items;

CREATE VIEW commerce.refund_measured_orders AS
 SELECT DISTINCT order_id
   FROM commerce.order_measured_quantities;

CREATE VIEW commerce.refund_order_facts AS
 SELECT id,
    store_id,
    customer_person_id,
    status,
    currency,
    total_minor
   FROM commerce.orders;

CREATE VIEW commerce.store_order_items AS
 SELECT l.provider_subject,
    oi.order_id,
    o.store_id,
    oi.item_id,
    oi.title,
    oi.unit,
    oi.unit_price_minor,
    oi.quantity,
    oi.line_total_minor,
        CASE
            WHEN (m.item_id IS NOT NULL) THEN jsonb_build_object('kind', m.kind, 'baseAmount', m.base_amount)
            ELSE NULL::jsonb
        END AS pack_measurement,
        CASE
            WHEN (mq.item_id IS NOT NULL) THEN jsonb_build_object('kind', mq.kind, 'baseUnit',
            CASE mq.kind
                WHEN 'mass'::text THEN 'غ'::text
                WHEN 'volume'::text THEN 'مل'::text
                WHEN 'length'::text THEN 'مم'::text
                ELSE NULL::text
            END, 'requestedBase', mq.requested_base, 'basisBase', mq.basis_base, 'rateMinor', mq.rate_minor, 'currency', mq.currency, 'offerRevision', (mq.offer_revision)::text, 'amountMinor', mq.amount_minor)
            ELSE NULL::jsonb
        END AS measured_quantity
   FROM (((((((commerce.order_items oi
     JOIN commerce.orders o ON ((o.id = oi.order_id)))
     JOIN merchants.store_owners so ON ((so.store_id = o.store_id)))
     JOIN merchants.merchants merchant ON (((merchant.id = so.merchant_id) AND (merchant.state = 'active'::text))))
     JOIN identity.identity_links l ON ((l.person_id = merchant.person_id)))
     JOIN identity.store_access_grants g ON (((g.store_id = o.store_id) AND (g.person_id = merchant.person_id) AND (g.revoked_at IS NULL))))
     LEFT JOIN commerce.order_pack_measurements m ON (((m.order_id = oi.order_id) AND (m.item_id = oi.item_id))))
     LEFT JOIN commerce.order_measured_quantities mq ON (((mq.order_id = oi.order_id) AND (mq.item_id = oi.item_id))));
GRANT SELECT ON TABLE commerce.store_order_items TO scope_runtime;

CREATE VIEW commerce.store_orders AS
 SELECT l.provider_subject,
    o.id,
    o.store_id,
    o.status,
    o.currency,
    o.total_minor,
    o.revision,
    COALESCE(d.stage,
        CASE
            WHEN (raw.stage = 'withdrawn'::text) THEN 'withdrawn'::text
            ELSE NULL::text
        END, ''::text) AS delivery_status,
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
    ( SELECT jsonb_build_object('vehicleType', (h.snapshot ->> 'vehicle_type'::text), 'plateNumber', (h.snapshot ->> 'plate_number'::text), 'makeModel', (h.snapshot ->> 'make_model'::text), 'color', (h.snapshot ->> 'color'::text)) AS jsonb_build_object
           FROM (fulfillment.vehicle_assignment_reservations vr
             JOIN LATERAL ( SELECT vh.snapshot
                   FROM fulfillment.vehicle_registry_history vh
                  WHERE ((vh.vehicle_id = vr.vehicle_id) AND (((vh.snapshot ->> 'identity_revision'::text))::bigint = vr.identity_revision) AND (vh.recorded_at <= vr.created_at))
                  ORDER BY vh.revision DESC
                 LIMIT 1) h ON (true))
          WHERE ((vr.id = raw.reservation_id) AND (vr.kind = 'store'::text) AND (vr.task_id = o.id))) AS assigned_vehicle
   FROM ((((((((commerce.orders o
     JOIN merchants.store_owners so ON ((so.store_id = o.store_id)))
     JOIN merchants.merchants m ON (((m.id = so.merchant_id) AND (m.state = 'active'::text))))
     JOIN identity.identity_links l ON ((l.person_id = m.person_id)))
     JOIN identity.store_access_grants g ON (((g.store_id = o.store_id) AND (g.person_id = m.person_id) AND (g.revoked_at IS NULL))))
     LEFT JOIN fulfillment.delivery_progress d ON ((d.order_id = o.id)))
     LEFT JOIN fulfillment.deliveries raw ON ((raw.order_id = o.id)))
     LEFT JOIN commerce.order_pickup_locations pl ON ((pl.order_id = o.id)))
     LEFT JOIN commerce.after_delivery_reviews r ON ((r.order_id = o.id)));
GRANT SELECT ON TABLE commerce.store_orders TO scope_runtime;
