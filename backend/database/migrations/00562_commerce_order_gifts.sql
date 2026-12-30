-- +goose Up
CREATE TABLE commerce.order_gifts (
 order_id bigint PRIMARY KEY REFERENCES commerce.orders(id),
 creation_xid xid8 NOT NULL DEFAULT pg_current_xact_id(),
 bound boolean NOT NULL DEFAULT false,
 gift jsonb
);

-- +goose StatementBegin
CREATE FUNCTION commerce.capture_order_gift_marker() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 INSERT INTO commerce.order_gifts(order_id) VALUES(NEW.id);
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.capture_order_gift_marker() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.preserve_order_gift() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF TG_OP='UPDATE' AND NOT OLD.bound AND NEW.bound AND OLD.creation_xid=pg_current_xact_id()
  AND (NEW.order_id,NEW.creation_xid) IS NOT DISTINCT FROM (OLD.order_id,OLD.creation_xid)
 THEN RETURN NEW; END IF;
 RAISE EXCEPTION 'Order gift is immutable' USING ERRCODE='55000';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.preserve_order_gift() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.bind_order_gift(subject uuid,target_order bigint,request_key uuid,reviewed jsonb) RETURNS bigint
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE person bigint; store bigint; marker commerce.order_gifts%ROWTYPE; selected jsonb;
BEGIN
 SELECT l.person_id INTO person FROM identity.identity_links l WHERE l.provider_subject=subject FOR SHARE;
 IF NOT FOUND THEN RETURN -4; END IF;
 SELECT o.store_id INTO store FROM commerce.orders o
 WHERE o.id=target_order AND o.request_id=request_key AND o.customer_person_id=person;
 IF NOT FOUND THEN RETURN -1; END IF;
 IF jsonb_typeof(reviewed) IS DISTINCT FROM 'object' OR reviewed->>'requestId' IS DISTINCT FROM request_key::text
  OR reviewed->>'storeId' IS DISTINCT FROM store::text THEN RETURN -2; END IF;
 selected:=reviewed->'gift';
 IF selected IS NOT NULL THEN
  IF jsonb_typeof(selected) IS DISTINCT FROM 'object' THEN RETURN -2; END IF;
  IF (selected-'message')<>'{}'::jsonb THEN RETURN -2; END IF;
  IF selected ? 'message' AND (jsonb_typeof(selected->'message') IS DISTINCT FROM 'string'
   OR NOT commerce.valid_preparation_note(selected->>'message')) THEN RETURN -2; END IF;
 END IF;
 SELECT * INTO marker FROM commerce.order_gifts WHERE order_id=target_order FOR UPDATE;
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
  IF marker.gift IS NOT DISTINCT FROM selected THEN RETURN 1; END IF;
  RETURN -1;
 END IF;
 IF marker.creation_xid<>pg_current_xact_id() THEN
  IF selected IS NULL THEN RETURN 1; END IF;
  RETURN -1;
 END IF;
 UPDATE commerce.order_gifts SET bound=true,gift=selected WHERE order_id=target_order;
 RETURN 1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.bind_order_gift(subject uuid,target_order bigint,request_key uuid,reviewed jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.bind_order_gift(subject uuid,target_order bigint,request_key uuid,reviewed jsonb) TO scope_runtime;

-- The safety decision remains owned by Commerce. Only the purchaser can read it.
-- +goose StatementBegin
CREATE FUNCTION commerce.customer_gift_receipt_available(subject uuid,target bigint) RETURNS boolean
 LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT EXISTS(SELECT FROM commerce.orders o JOIN identity.identity_links l ON l.person_id=o.customer_person_id
  WHERE l.provider_subject=subject AND o.id=target AND o.status NOT IN ('cancelled','rejected')
   AND NOT commerce.order_safety_active(o.id));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.customer_gift_receipt_available(subject uuid,target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.customer_gift_receipt_available(subject uuid,target bigint) TO scope_runtime;

CREATE VIEW commerce.customer_order_gifts AS
 SELECT l.provider_subject,g.order_id,g.gift,
  commerce.customer_gift_receipt_available(l.provider_subject,o.id) AS receipt_available
 FROM commerce.order_gifts g
 JOIN commerce.orders o ON o.id=g.order_id
 JOIN identity.identity_links l ON l.person_id=o.customer_person_id
 WHERE g.bound AND g.gift IS NOT NULL;
GRANT SELECT ON commerce.customer_order_gifts TO scope_runtime;
