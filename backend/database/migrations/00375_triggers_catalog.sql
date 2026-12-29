-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.advance_variable_offer_terms() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF (NEW.price_minor,NEW.currency,NEW.available,NEW.unit,NEW.purchase_limit,NEW.ordering_hours) IS DISTINCT FROM
    (OLD.price_minor,OLD.currency,OLD.available,OLD.unit,OLD.purchase_limit,OLD.ordering_hours) THEN
  UPDATE catalog.variable_offer_terms SET revision=revision+1 WHERE item_id=NEW.id;
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.advance_variable_offer_terms() FROM PUBLIC;
DROP TRIGGER advance_variable_offer_terms ON catalog.store_items;
CREATE TRIGGER advance_variable_offer_terms AFTER UPDATE OF price_minor,currency,available,unit,purchase_limit,ordering_hours
 ON catalog.store_items FOR EACH ROW EXECUTE FUNCTION catalog.advance_variable_offer_terms();
