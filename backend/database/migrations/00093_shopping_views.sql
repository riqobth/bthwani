-- +goose Up
CREATE VIEW shopping.request_projection AS
 SELECT id,
    product_url,
    options_text,
    quantity,
    state,
    accepted_quote_revision,
    revision,
    created_at,
    updated_at,
    ( SELECT jsonb_build_object('revision', q.revision, 'currency', q.currency, 'productMinor', q.product_minor, 'internationalShipMinor', q.international_ship_minor, 'dutiesFeesMinor', q.duties_fees_minor, 'localDeliveryMinor', q.local_delivery_minor, 'expiresAt', q.expires_at, 'estimatedDeliveryAt', q.estimated_delivery_at) AS jsonb_build_object
           FROM shopping.quotes q
          WHERE (q.request_id = r.id)
          ORDER BY q.revision DESC
         LIMIT 1) AS quote,
    ( SELECT jsonb_build_object('serviceAreaId', d.service_area_id, 'serviceAreaName', d.service_area_name, 'cityId', d.city_id, 'cityName', d.city_name) AS jsonb_build_object
           FROM shopping.delivery_destinations d
          WHERE (d.request_id = r.id)) AS destination
   FROM shopping.requests r;

CREATE VIEW shopping.customer_request_projection AS
 SELECT p.id,
    p.product_url,
    p.options_text,
    p.quantity,
    p.state,
    p.accepted_quote_revision,
    p.revision,
    p.created_at,
    p.updated_at,
    p.quote,
        CASE
            WHEN (d.request_id IS NULL) THEN NULL::jsonb
            ELSE jsonb_strip_nulls(jsonb_build_object('serviceAreaId', d.service_area_id, 'serviceAreaName', d.service_area_name, 'cityId', d.city_id, 'cityName', d.city_name, 'address', d.address, 'recipientName', d.recipient_name, 'latitude', d.latitude, 'longitude', d.longitude))
        END AS destination
   FROM (shopping.request_projection p
     LEFT JOIN shopping.delivery_destinations d ON ((d.request_id = p.id)));











CREATE VIEW shopping.confirmed_hub_purchases AS
 SELECT a.id,
    a.request_id
   FROM ((shopping.purchase_attempts a
     JOIN shopping.purchase_events e ON (((e.attempt_id = a.id) AND (e.status = 'confirmed'::text))))
     JOIN shopping.requests r ON ((r.id = a.request_id)))
  WHERE ((a.status = 'confirmed'::text) AND (a.expected_revision IS NOT NULL) AND (a.quote_revision = r.accepted_quote_revision) AND (a.external_ref = r.purchase_ref) AND (e.external_ref = r.purchase_ref) AND (e.to_revision <= r.revision));

CREATE VIEW shopping.hub_request_projection AS
 SELECT r.id,
    r.product_url,
    r.options_text,
    r.quantity,
    r.state,
    r.revision,
    r.purchase_ref,
    h.condition_note,
    h.received_at,
    h.from_revision,
    (EXISTS ( SELECT
           FROM shopping.confirmed_hub_purchases p
          WHERE (p.request_id = r.id))) AS purchase_verified
   FROM (shopping.requests r
     LEFT JOIN shopping.hub_receipts h ON ((h.request_id = r.id)));
