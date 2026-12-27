-- +goose Up
CREATE TABLE commerce.cash_order_confirmations (
    order_id bigint NOT NULL,
    confirmed_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    required_at_creation boolean NOT NULL
);

CREATE TABLE commerce.checkout_attempts (
    request_id uuid NOT NULL,
    customer_person_id bigint NOT NULL,
    reviewed_body jsonb NOT NULL,
    closed boolean DEFAULT false NOT NULL,
    journey_id uuid,
    CONSTRAINT checkout_attempts_check CHECK (((jsonb_typeof(reviewed_body) = 'object'::text) AND (octet_length((reviewed_body)::text) <= 65536) AND ((reviewed_body ->> 'requestId'::text) = (request_id)::text)))
);

CREATE TABLE commerce.checkout_journeys (
    id uuid NOT NULL,
    customer_person_id bigint NOT NULL,
    created_at timestamp with time zone DEFAULT statement_timestamp() NOT NULL
);

CREATE TABLE commerce.order_items (
    order_id bigint NOT NULL,
    item_id bigint NOT NULL,
    title text NOT NULL,
    unit text NOT NULL,
    unit_price_minor bigint NOT NULL,
    quantity integer NOT NULL,
    line_total_minor bigint NOT NULL,
    stock_id uuid NOT NULL,
    catalog_stock_id uuid NOT NULL,
    CONSTRAINT order_items_line_total_minor_check CHECK (((line_total_minor >= 0) AND (line_total_minor <= '9007199254740991'::bigint))),
    CONSTRAINT order_items_quantity_check CHECK ((quantity > 0)),
    CONSTRAINT order_items_title_check CHECK (((char_length(title) >= 1) AND (char_length(title) <= 120))),
    CONSTRAINT order_items_unit_check CHECK (((char_length(unit) >= 1) AND (char_length(unit) <= 40))),
    CONSTRAINT order_items_unit_price_minor_check CHECK (((unit_price_minor >= 0) AND (unit_price_minor <= '9007199254740991'::bigint)))
);

CREATE TABLE commerce.order_measured_quantities (
    order_id bigint NOT NULL,
    item_id bigint NOT NULL,
    kind text NOT NULL,
    requested_base integer NOT NULL,
    basis_base integer NOT NULL,
    rate_minor bigint NOT NULL,
    currency text NOT NULL,
    offer_revision bigint NOT NULL,
    amount_minor bigint NOT NULL,
    CONSTRAINT order_measured_quantities_amount_minor_check CHECK (((amount_minor >= 0) AND (amount_minor <= '9007199254740991'::bigint))),
    CONSTRAINT order_measured_quantities_basis_base_check CHECK ((basis_base = 1000)),
    CONSTRAINT order_measured_quantities_check CHECK (((catalog.measured_price_minor(rate_minor, (requested_base)::bigint) IS NOT NULL) AND (amount_minor = catalog.measured_price_minor(rate_minor, (requested_base)::bigint)))),
    CONSTRAINT order_measured_quantities_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT order_measured_quantities_kind_check CHECK ((kind = ANY (ARRAY['mass'::text, 'volume'::text, 'length'::text]))),
    CONSTRAINT order_measured_quantities_offer_revision_check CHECK ((offer_revision > 0)),
    CONSTRAINT order_measured_quantities_rate_minor_check CHECK (((rate_minor >= 0) AND (rate_minor <= '9007199254740991'::bigint))),
    CONSTRAINT order_measured_quantities_requested_base_check CHECK ((requested_base > 0))
);

CREATE TABLE commerce.order_pack_measurements (
    order_id bigint NOT NULL,
    item_id bigint NOT NULL,
    kind text NOT NULL,
    base_amount bigint NOT NULL,
    CONSTRAINT order_pack_measurements_base_amount_check CHECK (((base_amount >= 1) AND (base_amount <= '9007199254740991'::bigint))),
    CONSTRAINT order_pack_measurements_kind_check CHECK ((kind = ANY (ARRAY['mass'::text, 'volume'::text, 'length'::text])))
);

CREATE TABLE commerce.orders (
    id bigint NOT NULL,
    request_id uuid NOT NULL,
    customer_person_id bigint NOT NULL,
    store_id bigint NOT NULL,
    status text NOT NULL,
    currency text NOT NULL,
    total_minor bigint NOT NULL,
    revision bigint DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    handover_method text,
    delivery_service_area_id bigint,
    delivery_city_name text,
    delivery_service_area_name text,
    delivery_address text,
    recipient_name text,
    delivery_source text,
    delivery_latitude double precision,
    delivery_longitude double precision,
    CONSTRAINT order_delivery_pin_pair CHECK ((((delivery_latitude IS NULL) AND (delivery_longitude IS NULL)) OR ((handover_method IS NOT NULL) AND (handover_method = 'delivery'::text) AND (delivery_latitude IS NOT NULL) AND (delivery_longitude IS NOT NULL) AND ((delivery_latitude >= ('-90'::integer)::double precision) AND (delivery_latitude <= (90)::double precision)) AND ((delivery_longitude >= ('-180'::integer)::double precision) AND (delivery_longitude <= (180)::double precision))))),
    CONSTRAINT orders_currency_check CHECK ((currency ~ '^[A-Z]{3}$'::text)),
    CONSTRAINT orders_delivery_address_check CHECK (((delivery_address IS NULL) OR ((char_length(delivery_address) >= 1) AND (char_length(delivery_address) <= 240) AND (btrim(delivery_address) = delivery_address) AND (delivery_address !~ '[[:cntrl:]]'::text)))),
    CONSTRAINT orders_delivery_city_name_check CHECK (((delivery_city_name IS NULL) OR ((char_length(delivery_city_name) >= 1) AND (char_length(delivery_city_name) <= 100) AND (btrim(delivery_city_name) = delivery_city_name) AND (delivery_city_name !~ '[[:cntrl:]]'::text)))),
    CONSTRAINT orders_delivery_service_area_name_check CHECK (((delivery_service_area_name IS NULL) OR ((char_length(delivery_service_area_name) >= 1) AND (char_length(delivery_service_area_name) <= 100) AND (btrim(delivery_service_area_name) = delivery_service_area_name) AND (delivery_service_area_name !~ '[[:cntrl:]]'::text)))),
    CONSTRAINT orders_delivery_source_check CHECK (((delivery_source IS NULL) OR (delivery_source = ANY (ARRAY['bthwani'::text, 'store'::text])))),
    CONSTRAINT orders_handover_delivery_fields_check CHECK ((((handover_method = 'delivery'::text) AND (delivery_service_area_id IS NOT NULL) AND (delivery_city_name IS NOT NULL) AND (delivery_service_area_name IS NOT NULL) AND (delivery_address IS NOT NULL) AND (recipient_name IS NOT NULL)) OR ((handover_method IS DISTINCT FROM 'delivery'::text) AND (delivery_service_area_id IS NULL) AND (delivery_city_name IS NULL) AND (delivery_service_area_name IS NULL) AND (delivery_address IS NULL) AND (recipient_name IS NULL)))),
    CONSTRAINT orders_handover_method_check CHECK (((handover_method IS NULL) OR (handover_method = ANY (ARRAY['pickup'::text, 'delivery'::text])))),
    CONSTRAINT orders_id_check CHECK (((id >= 1) AND (id <= '9007199254740991'::bigint))),
    CONSTRAINT orders_recipient_name_check CHECK (((recipient_name IS NULL) OR ((char_length(recipient_name) >= 1) AND (char_length(recipient_name) <= 100) AND (btrim(recipient_name) = recipient_name) AND (recipient_name !~ '[[:cntrl:]]'::text)))),
    CONSTRAINT orders_revision_check CHECK ((revision > 0)),
    CONSTRAINT orders_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'accepted'::text, 'ready'::text, 'completed'::text, 'cancelled'::text, 'rejected'::text]))),
    CONSTRAINT orders_total_minor_check CHECK (((total_minor >= 0) AND (total_minor <= '9007199254740991'::bigint)))
);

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

CREATE TABLE commerce.order_pickup_locations (
    order_id bigint NOT NULL,
    location jsonb NOT NULL,
    CONSTRAINT order_pickup_locations_location_check CHECK ((jsonb_typeof(location) = 'object'::text))
);

CREATE TABLE commerce.return_inspections (
    order_id bigint NOT NULL,
    item_id bigint NOT NULL,
    quantity integer NOT NULL,
    received_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    received_by bigint NOT NULL,
    condition text,
    inspected_at timestamp with time zone,
    inspected_by bigint,
    CONSTRAINT return_inspections_check CHECK (((condition IS NULL) = (inspected_at IS NULL))),
    CONSTRAINT return_inspections_check1 CHECK (((inspected_at IS NULL) = (inspected_by IS NULL))),
    CONSTRAINT return_inspections_check2 CHECK (((inspected_at IS NULL) OR (inspected_at >= received_at))),
    CONSTRAINT return_inspections_condition_check CHECK ((condition = ANY (ARRAY['damaged'::text, 'different_item'::text, 'apparently_intact'::text, 'inconclusive'::text]))),
    CONSTRAINT return_inspections_quantity_check CHECK (((quantity >= 1) AND (quantity <= 10000)))
);

CREATE VIEW commerce.return_inspection_projection AS
 SELECT order_id,
    item_id,
    jsonb_build_object('orderId', order_id, 'itemId', item_id, 'quantity', quantity, 'receivedAt', received_at, 'condition', condition, 'inspectedAt', inspected_at) AS detail
   FROM commerce.return_inspections r;
