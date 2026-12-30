-- +goose Up
-- Store integrations receive a minimal order projection. The caller supplies
-- the Store scope established by the verified developer credential.
-- +goose StatementBegin
CREATE FUNCTION commerce.read_integration_store_orders(target_store bigint) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT coalesce(jsonb_agg(jsonb_build_object(
   'orderId',o.id,'storeId',o.store_id,'status',o.status,'revision',o.revision::text
 ) ORDER BY o.id DESC),'[]'::jsonb)
 FROM (SELECT id,store_id,status,revision FROM commerce.orders
       WHERE store_id=target_store AND target_store BETWEEN 1 AND 9007199254740991
       ORDER BY id DESC LIMIT 50) o;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.read_integration_store_orders(target_store bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.read_integration_store_orders(target_store bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.publish_integration_order_event() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE event_type text; event_id text;
BEGIN
 IF TG_OP='UPDATE' AND NEW.status IS NOT DISTINCT FROM OLD.status THEN RETURN NEW; END IF;
 event_type:=CASE WHEN TG_OP='INSERT' THEN 'order.created' ELSE 'order.status_changed' END;
 event_id:='order:'||NEW.id::text||':'||NEW.revision::text||':'||event_type;
 PERFORM developer.enqueue_webhook_delivery('store:'||NEW.store_id::text,event_id,event_type,
  jsonb_build_object('eventId',event_id,'eventType',event_type,'data',jsonb_build_object(
   'orderId',NEW.id,'storeId',NEW.store_id,'status',NEW.status,'revision',NEW.revision::text)));
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.publish_integration_order_event() FROM PUBLIC;
