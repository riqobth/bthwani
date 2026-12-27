-- +goose Up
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

CREATE SEQUENCE commerce.order_ids
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    MAXVALUE 9007199254740991
    CACHE 1;

CREATE TABLE commerce.order_message_audio (
    message_id bigint NOT NULL,
    media_type text NOT NULL,
    content bytea NOT NULL,
    CONSTRAINT order_message_audio_check CHECK ((((media_type = 'audio/mp4'::text) AND (SUBSTRING(content FROM 5 FOR 4) = decode('66747970'::text, 'hex'::text))) OR ((media_type = 'audio/webm'::text) AND (SUBSTRING(content FROM 1 FOR 4) = decode('1a45dfa3'::text, 'hex'::text))) OR ((media_type = 'audio/ogg'::text) AND (SUBSTRING(content FROM 1 FOR 4) = decode('4f676753'::text, 'hex'::text)) AND (POSITION((decode('4f70757348656164'::text, 'hex'::text)) IN (SUBSTRING(content FROM 1 FOR 128))) > 0)))),
    CONSTRAINT order_message_audio_content_check CHECK (((octet_length(content) >= 12) AND (octet_length(content) <= 1048576))),
    CONSTRAINT order_message_audio_media_type_check CHECK ((media_type = ANY (ARRAY['audio/mp4'::text, 'audio/webm'::text, 'audio/ogg'::text])))
);

CREATE TABLE commerce.order_message_documents (
    message_id bigint NOT NULL,
    content bytea NOT NULL,
    CONSTRAINT order_message_documents_content_check CHECK (((octet_length(content) >= 12) AND (octet_length(content) <= 1048576))),
    CONSTRAINT order_message_documents_content_check1 CHECK (((SUBSTRING(content FROM 1 FOR 5) = decode('255044462d'::text, 'hex'::text)) AND (POSITION((decode('2525454f46'::text, 'hex'::text)) IN (SUBSTRING(content FROM GREATEST(1, (octet_length(content) - 1023))))) > 0)))
);

CREATE TABLE commerce.order_message_reads (
    order_id bigint NOT NULL,
    reader_id bigint NOT NULL,
    reader_role text NOT NULL,
    through_id bigint NOT NULL,
    CONSTRAINT order_message_reads_reader_role_check CHECK ((reader_role = ANY (ARRAY['customer'::text, 'merchant'::text])))
);

ALTER TABLE commerce.order_messages ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME commerce.order_messages_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE commerce.order_saved_addresses (
    order_id bigint NOT NULL,
    address_id bigint NOT NULL,
    CONSTRAINT order_saved_addresses_address_id_check CHECK (((address_id >= 1) AND (address_id <= '9007199254740991'::bigint)))
);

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
