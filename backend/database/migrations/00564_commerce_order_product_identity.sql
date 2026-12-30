-- +goose Up
-- Legacy rows remain unknown because offer-to-product mappings can change.
ALTER TABLE commerce.order_items
 ADD COLUMN catalog_product_id bigint REFERENCES catalog.products(id),
 ADD COLUMN catalog_variant_id bigint REFERENCES catalog.variants(id),
 ADD CONSTRAINT order_item_catalog_product_pair CHECK ((catalog_product_id IS NULL)=(catalog_variant_id IS NULL));

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.capture_order_catalog_identity() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF TG_OP='UPDATE' THEN
  IF (NEW.catalog_identity_version,NEW.catalog_product_id,NEW.catalog_variant_id)
   IS DISTINCT FROM (OLD.catalog_identity_version,OLD.catalog_product_id,OLD.catalog_variant_id) THEN
   RAISE EXCEPTION 'Order catalogue identity is immutable' USING ERRCODE='23514';
  END IF;
  RETURN NEW;
 END IF;
 IF NOT catalog.lock_allergen_identity(NEW.item_id) THEN
  RAISE EXCEPTION 'Catalogue identity is changing' USING ERRCODE='40001';
 END IF;
 SELECT catalog.offer_snapshot_identity(i.id),v.product_id,v.id
 INTO NEW.catalog_identity_version,NEW.catalog_product_id,NEW.catalog_variant_id
 FROM catalog.store_items i JOIN commerce.orders o ON o.id=NEW.order_id AND o.store_id=i.store_id
 JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
 JOIN catalog.variants v ON v.id=k.variant_id
 WHERE i.id=NEW.item_id AND i.stock_id=NEW.catalog_stock_id;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.capture_order_catalog_identity() FROM PUBLIC;

-- PostgreSQL expands view columns at creation time. Preserve the effective
-- item filter while exposing the newly captured identity to its consumers.
CREATE OR REPLACE VIEW commerce.effective_order_items AS
 SELECT i.* FROM commerce.order_items i
 WHERE NOT EXISTS (
  SELECT FROM commerce.order_item_removal_proposals p
  JOIN commerce.order_item_removal_decisions d ON d.proposal_id=p.id AND d.accepted
  WHERE p.order_id=i.order_id AND i.item_id=ANY(p.item_ids)
 );
