-- +goose Up

-- +goose StatementBegin
CREATE FUNCTION catalog.observe_reorder_offer() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE root uuid;
BEGIN
 IF TG_OP<>'INSERT' THEN
  FOR root IN SELECT id FROM inventory.stock WHERE catalog_stock_id=OLD.stock_id
   AND EXISTS(SELECT FROM inventory.reorder_thresholds t WHERE t.stock_id=inventory.stock.id) LOOP
   PERFORM notifications.signal_reorder(root);
  END LOOP;
 END IF;
 IF TG_OP<>'DELETE' THEN
  FOR root IN SELECT id FROM inventory.stock WHERE catalog_stock_id=NEW.stock_id
   AND EXISTS(SELECT FROM inventory.reorder_thresholds t WHERE t.stock_id=inventory.stock.id) LOOP
   PERFORM notifications.signal_reorder(root);
  END LOOP;
 END IF;
 RETURN NULL;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.observe_reorder_offer() FROM PUBLIC;
