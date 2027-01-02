-- +goose Up
-- A request is informational. It creates no order line, payment or custody obligation.
CREATE TABLE commerce.order_on_way_requests (
 order_id bigint PRIMARY KEY REFERENCES commerce.orders(id),
 creation_xid xid8 NOT NULL DEFAULT pg_current_xact_id(),
 bound boolean NOT NULL DEFAULT false,
 request_text text CHECK(request_text IS NULL OR commerce.valid_preparation_note(request_text))
);

-- +goose StatementBegin
CREATE FUNCTION commerce.capture_order_on_way_marker() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 INSERT INTO commerce.order_on_way_requests(order_id) VALUES(NEW.id);
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.capture_order_on_way_marker() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.preserve_order_on_way_request() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF TG_OP='UPDATE' AND NOT OLD.bound AND NEW.bound AND OLD.creation_xid=pg_current_xact_id()
  AND (NEW.order_id,NEW.creation_xid) IS NOT DISTINCT FROM (OLD.order_id,OLD.creation_xid)
 THEN RETURN NEW; END IF;
 RAISE EXCEPTION 'Order on-way request is immutable' USING ERRCODE='55000';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.preserve_order_on_way_request() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.bind_order_on_way_request(subject uuid,target_order bigint,request_key uuid,reviewed jsonb) RETURNS bigint
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE person bigint; ord commerce.orders%ROWTYPE; marker commerce.order_on_way_requests%ROWTYPE; selected text;
BEGIN
 SELECT l.person_id INTO person FROM identity.identity_links l WHERE l.provider_subject=subject FOR SHARE;
 IF NOT FOUND THEN RETURN -4; END IF;
 SELECT * INTO ord FROM commerce.orders o WHERE o.id=target_order AND o.request_id=request_key AND o.customer_person_id=person;
 IF NOT FOUND THEN RETURN -1; END IF;
 IF jsonb_typeof(reviewed) IS DISTINCT FROM 'object' OR reviewed->>'requestId' IS DISTINCT FROM request_key::text
  OR reviewed->>'storeId' IS DISTINCT FROM ord.store_id::text THEN RETURN -2; END IF;
 IF reviewed ? 'onTheWayRequest' THEN
  selected:=reviewed->>'onTheWayRequest';
  IF jsonb_typeof(reviewed->'onTheWayRequest') IS DISTINCT FROM 'string'
   OR NOT commerce.valid_preparation_note(selected) OR ord.handover_method IS DISTINCT FROM 'delivery'
   OR ord.delivery_source IS DISTINCT FROM 'bthwani' THEN RETURN -2; END IF;
 END IF;
 SELECT * INTO marker FROM commerce.order_on_way_requests WHERE order_id=target_order FOR UPDATE;
 IF (selected IS NOT NULL OR EXISTS(SELECT FROM commerce.checkout_attempts a WHERE a.request_id=request_key))
  AND NOT EXISTS(SELECT FROM commerce.checkout_attempts a WHERE a.request_id=request_key
   AND a.customer_person_id=person AND a.reviewed_body=reviewed
   AND (NOT a.closed OR marker.bound OR marker.order_id IS NULL OR marker.creation_xid<>pg_current_xact_id()))
 THEN RETURN -1; END IF;
 IF marker.order_id IS NULL THEN
  IF selected IS NULL THEN RETURN 1; END IF;
  RETURN -1;
 END IF;
 IF marker.bound THEN
  IF marker.request_text IS NOT DISTINCT FROM selected THEN RETURN 1; END IF;
  RETURN -1;
 END IF;
 IF marker.creation_xid<>pg_current_xact_id() THEN
  IF selected IS NULL THEN RETURN 1; END IF;
  RETURN -1;
 END IF;
 UPDATE commerce.order_on_way_requests SET bound=true,request_text=selected WHERE order_id=target_order;
 RETURN 1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.bind_order_on_way_request(subject uuid,target_order bigint,request_key uuid,reviewed jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.bind_order_on_way_request(subject uuid,target_order bigint,request_key uuid,reviewed jsonb) TO scope_runtime;

CREATE VIEW commerce.customer_on_way_requests AS
 SELECT l.provider_subject,r.order_id,r.request_text FROM commerce.order_on_way_requests r
 JOIN commerce.orders o ON o.id=r.order_id
 JOIN identity.identity_links l ON l.person_id=o.customer_person_id
 WHERE r.bound AND r.request_text IS NOT NULL;
GRANT SELECT ON commerce.customer_on_way_requests TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.captain_on_way_request(subject uuid,target bigint) RETURNS text
 LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT r.request_text FROM commerce.order_on_way_requests r
 JOIN fulfillment.deliveries d ON d.order_id=r.order_id
 JOIN fulfillment.captains c ON c.person_id=d.captain_id AND c.active
 JOIN identity.identity_links l ON l.person_id=c.person_id
 WHERE l.provider_subject=subject AND r.order_id=target AND r.bound
  AND d.stage IN ('assigned','authorized','picked_up') AND NOT commerce.order_safety_active(target);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.captain_on_way_request(subject uuid,target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.captain_on_way_request(subject uuid,target bigint) TO scope_runtime;
