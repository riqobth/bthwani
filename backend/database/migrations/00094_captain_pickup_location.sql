-- +goose Up
CREATE TABLE fulfillment.pickup_locations (
    order_id bigint PRIMARY KEY REFERENCES fulfillment.deliveries(order_id),
    store_name text NOT NULL CHECK (char_length(store_name) BETWEEN 1 AND 100),
    city text NOT NULL CHECK (char_length(city) BETWEEN 1 AND 100),
    address text NOT NULL CHECK (char_length(address) BETWEEN 1 AND 240)
);
REVOKE ALL ON fulfillment.pickup_locations FROM PUBLIC, scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION fulfillment.capture_pickup_location() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
    INSERT INTO fulfillment.pickup_locations(order_id,store_name,city,address)
    SELECT NEW.order_id,s.name,s.city,s.address
    FROM commerce.orders o JOIN merchants.direct_stores s ON s.id=o.store_id
    WHERE o.id=NEW.order_id AND char_length(s.name) BETWEEN 1 AND 100
      AND char_length(s.city) BETWEEN 1 AND 100 AND char_length(s.address) BETWEEN 1 AND 240
      AND s.name=btrim(s.name) AND s.city=btrim(s.city) AND s.address=btrim(s.address)
      AND s.name !~ '[[:cntrl:]]' AND s.city !~ '[[:cntrl:]]' AND s.address !~ '[[:cntrl:]]';
    RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION fulfillment.capture_pickup_location() FROM PUBLIC, scope_runtime;
CREATE TRIGGER capture_pickup_location AFTER INSERT ON fulfillment.deliveries
FOR EACH ROW EXECUTE FUNCTION fulfillment.capture_pickup_location();

CREATE OR REPLACE VIEW fulfillment.captain_board AS
    SELECT t.provider_subject,t.order_id,t.store_id,t.stage,t.revision,
      coalesce(d.handoff_code, '') AS handoff_code,
      coalesce(ceil(extract(epoch FROM d.offer_expires_at-statement_timestamp())),0)::integer AS offer_seconds,
      o.delivery_service_area_id,o.delivery_city_name,o.delivery_service_area_name,
      CASE WHEN d.captain_id IS NOT NULL AND t.stage IN ('assigned','authorized','picked_up')
           THEN o.delivery_address ELSE NULL::text END AS delivery_address,
      CASE WHEN d.captain_id IS NOT NULL AND t.stage IN ('assigned','authorized','picked_up')
           THEN o.recipient_name ELSE NULL::text END AS recipient_name,
      o.delivery_source,
      CASE WHEN t.stage IN ('assigned','authorized') AND d.captain_id IS NOT NULL
           THEN p.store_name END AS pickup_store_name,
      CASE WHEN t.stage IN ('assigned','authorized') AND d.captain_id IS NOT NULL
           THEN p.city END AS pickup_city,
      CASE WHEN t.stage IN ('assigned','authorized') AND d.captain_id IS NOT NULL
           THEN p.address END AS pickup_address
    FROM fulfillment.captain_tasks t
    JOIN fulfillment.deliveries d ON d.order_id=t.order_id
    JOIN commerce.orders o ON o.id=t.order_id
    LEFT JOIN fulfillment.pickup_locations p ON p.order_id=t.order_id;

-- +goose Down
-- Forward recovery preserves dispatch snapshots and compatible projections.
