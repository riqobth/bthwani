-- +goose Up
CREATE TABLE commerce.return_inspections (
    order_id bigint NOT NULL REFERENCES commerce.after_delivery_reviews(order_id),
    item_id bigint NOT NULL,
    quantity integer NOT NULL CHECK (quantity BETWEEN 1 AND 10000),
    received_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    received_by bigint NOT NULL REFERENCES identity.people(id),
    condition text CHECK (condition IN ('damaged','different_item','apparently_intact','inconclusive')),
    inspected_at timestamptz,
    inspected_by bigint REFERENCES identity.people(id),
    PRIMARY KEY (order_id,item_id),
    FOREIGN KEY (order_id,item_id) REFERENCES commerce.order_items(order_id,item_id),
    CHECK ((condition IS NULL)=(inspected_at IS NULL)),
    CHECK ((inspected_at IS NULL)=(inspected_by IS NULL)),
    CHECK (inspected_at IS NULL OR inspected_at>=received_at)
);
REVOKE ALL ON commerce.return_inspections FROM PUBLIC,scope_runtime;

CREATE VIEW commerce.return_inspection_projection AS
    SELECT r.order_id,r.item_id,
        jsonb_build_object('orderId',r.order_id,'itemId',r.item_id,'quantity',r.quantity,
           'receivedAt',r.received_at,'condition',r.condition,'inspectedAt',r.inspected_at) AS detail
    FROM commerce.return_inspections r;
REVOKE ALL ON commerce.return_inspection_projection FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.record_return_inspection(subject uuid,target_store bigint,target_order bigint,
    target_item bigint,action text,units integer,observed_condition text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; sold_units integer; report commerce.after_delivery_reviews%ROWTYPE;
    intake commerce.return_inspections%ROWTYPE;
BEGIN
    IF action='receive' THEN
        IF units IS NULL OR units NOT BETWEEN 1 AND 10000 OR observed_condition IS NOT NULL
        THEN RETURN '400'::jsonb; END IF;
    ELSIF action='inspect' THEN
        IF units IS NOT NULL OR observed_condition IS NULL
          OR observed_condition NOT IN ('damaged','different_item','apparently_intact','inconclusive')
        THEN RETURN '400'::jsonb; END IF;
    ELSE RETURN '400'::jsonb;
    END IF;

    SELECT m.person_id,oi.quantity INTO actor,sold_units
    FROM commerce.orders o
    JOIN commerce.order_items oi ON oi.order_id=o.id AND oi.item_id=target_item
    JOIN merchants.store_owners so ON so.store_id=o.store_id
    JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
    JOIN identity.identity_links l ON l.person_id=m.person_id
    JOIN identity.store_access_grants g ON g.store_id=o.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
    WHERE o.id=target_order AND o.store_id=target_store AND o.status='completed' AND l.provider_subject=subject
    FOR SHARE OF o,oi,so,m,l,g;
    IF NOT FOUND THEN RETURN '404'::jsonb; END IF;

    SELECT * INTO report FROM commerce.after_delivery_reviews WHERE order_id=target_order FOR SHARE;
    IF NOT FOUND OR report.acknowledged_at IS NULL OR report.reason='missing_item' THEN RETURN '409'::jsonb; END IF;

    IF action='receive' THEN
        IF units>sold_units THEN RETURN '409'::jsonb; END IF;
        INSERT INTO commerce.return_inspections(order_id,item_id,quantity,received_by,received_at)
        VALUES(target_order,target_item,units,actor,greatest(clock_timestamp(),report.acknowledged_at))
        ON CONFLICT (order_id,item_id) DO NOTHING;
    END IF;
    SELECT * INTO intake FROM commerce.return_inspections
    WHERE order_id=target_order AND item_id=target_item FOR UPDATE;
    IF NOT FOUND THEN RETURN '409'::jsonb; END IF;

    IF action='receive' THEN
        IF intake.quantity<>units THEN RETURN '409'::jsonb; END IF;
    ELSIF intake.condition IS NULL THEN
        UPDATE commerce.return_inspections
        SET condition=observed_condition,inspected_at=greatest(clock_timestamp(),intake.received_at),inspected_by=actor
        WHERE order_id=target_order AND item_id=target_item;
    ELSIF intake.condition<>observed_condition THEN RETURN '409'::jsonb;
    END IF;
    RETURN (SELECT detail FROM commerce.return_inspection_projection WHERE order_id=target_order AND item_id=target_item);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.record_return_inspection(uuid,bigint,bigint,bigint,text,integer,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION commerce.record_return_inspection(uuid,bigint,bigint,bigint,text,integer,text) TO scope_runtime;

CREATE OR REPLACE VIEW commerce.customer_orders AS
    SELECT l.provider_subject, o.id, o.store_id, o.status, o.currency, o.total_minor, o.revision,
           coalesce(d.stage,'')::text AS delivery_status,
           CASE
             WHEN o.total_minor = 0 THEN 'not_required'
             WHEN EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key = 'order_release:' || o.id::text) THEN 'released'
             WHEN EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key = 'order_settle:' || o.id::text) THEN 'settled'
             WHEN EXISTS (SELECT FROM finance.journal_entries WHERE idempotency_key = 'order_hold:' || o.id::text) THEN 'held'
             ELSE 'unpaid'
           END AS payment_status,
           o.handover_method, o.delivery_service_area_id, o.delivery_city_name,
           o.delivery_service_area_name, o.delivery_address, o.recipient_name,
           o.delivery_source, pl.location AS pickup_location,
           CASE WHEN r.order_id IS NOT NULL THEN jsonb_build_object(
               'orderId',r.order_id,'reason',r.reason,'submittedAt',r.submitted_at,'acknowledgedAt',r.acknowledged_at) END AS after_delivery_review,
           (SELECT jsonb_agg(x.detail ORDER BY x.item_id) FROM commerce.return_inspection_projection x
            WHERE x.order_id=o.id) AS returned_items
    FROM commerce.orders o
    JOIN identity.identity_links l ON l.person_id = o.customer_person_id
    LEFT JOIN fulfillment.delivery_progress d ON d.order_id = o.id
    LEFT JOIN commerce.order_pickup_locations pl ON pl.order_id=o.id
    LEFT JOIN commerce.after_delivery_reviews r ON r.order_id=o.id;

CREATE OR REPLACE VIEW commerce.store_orders AS
    SELECT l.provider_subject, o.id, o.store_id, o.status, o.currency, o.total_minor, o.revision,
           coalesce(d.stage,'')::text AS delivery_status,
           o.handover_method, o.delivery_service_area_id, o.delivery_city_name,
           o.delivery_service_area_name, o.delivery_address, o.recipient_name,
           o.delivery_source, pl.location AS pickup_location,
           CASE WHEN r.order_id IS NOT NULL THEN jsonb_build_object(
               'orderId',r.order_id,'reason',r.reason,'submittedAt',r.submitted_at,'acknowledgedAt',r.acknowledged_at) END AS after_delivery_review,
           (SELECT jsonb_agg(x.detail ORDER BY x.item_id) FROM commerce.return_inspection_projection x
            WHERE x.order_id=o.id) AS returned_items
    FROM commerce.orders o
    JOIN merchants.store_owners so ON so.store_id = o.store_id
    JOIN merchants.merchants m ON m.id = so.merchant_id AND m.state = 'active'
    JOIN identity.identity_links l ON l.person_id = m.person_id
    JOIN identity.store_access_grants g ON g.store_id = o.store_id AND g.person_id = m.person_id AND g.revoked_at IS NULL
    LEFT JOIN fulfillment.delivery_progress d ON d.order_id = o.id
    LEFT JOIN commerce.order_pickup_locations pl ON pl.order_id=o.id
    LEFT JOIN commerce.after_delivery_reviews r ON r.order_id=o.id;
