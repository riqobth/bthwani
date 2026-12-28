-- +goose Up
-- Historic public lifecycles are incomplete. A hidden creation receipt with an
-- unchanged revision proves the Offer has never been published. Retain a
-- silent baseline for every other pre-existing Offer.
CREATE TABLE catalog.offer_publications (
 item_id bigint PRIMARY KEY REFERENCES catalog.store_items(id) ON DELETE CASCADE,
 store_id bigint NOT NULL REFERENCES merchants.stores(id),
 first_public_at timestamptz
);
INSERT INTO catalog.offer_publications(item_id,store_id,first_public_at)
 SELECT i.id,i.store_id,NULL FROM catalog.store_items i
 WHERE NOT (NOT i.available AND i.revision=1 AND EXISTS(
  SELECT FROM catalog.offer_creation_receipts r WHERE r.offer_id=i.id AND NOT r.available));

CREATE TABLE catalog.offer_publication_signals (
 transaction_id bigint NOT NULL,store_id bigint NOT NULL,item_id bigint NOT NULL,
 PRIMARY KEY(transaction_id,store_id,item_id)
);

-- +goose StatementBegin
CREATE FUNCTION catalog.lock_store_offer_publication(target bigint) RETURNS void
 LANGUAGE sql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT pg_advisory_xact_lock(hashtextextended('bthwani.store-offer-publication:'||target::text,0));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.lock_store_offer_publication(target bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.offer_publicly_visible(target bigint) RETURNS boolean
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT EXISTS(SELECT FROM catalog.public_store_items WHERE id=target)
 OR EXISTS(SELECT FROM catalog.alertable_store_items i WHERE i.id=target AND i.measured
  AND catalog.public_variable_offer(i.store_id,i.id) IS NOT NULL);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.offer_publicly_visible(target bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.signal_offer_publication(target bigint) RETURNS void
 LANGUAGE sql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 INSERT INTO catalog.offer_publication_signals(transaction_id,store_id,item_id)
 SELECT txid_current(),i.store_id,i.id FROM catalog.store_items i WHERE i.id=target
 AND NOT EXISTS(SELECT FROM catalog.offer_publications WHERE item_id=target)
 ON CONFLICT DO NOTHING;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.signal_offer_publication(target bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.signal_store_offer_publications(target_store bigint) RETURNS void
 LANGUAGE sql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 -- A Store signal exists even when its current snapshot has no Offers.
 INSERT INTO catalog.offer_publication_signals(transaction_id,store_id,item_id)
 VALUES(txid_current(),target_store,0) ON CONFLICT DO NOTHING;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.signal_store_offer_publications(target_store bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.flush_offer_publications() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE store bigint;
BEGIN
 -- Consent changes take the exclusive boundary lock. Publication and Store
 -- follow changes also serialize per Store before observing the final state.
 PERFORM pg_advisory_xact_lock_shared(hashtextextended('bthwani.store-marketing-boundary',0));
 FOR store IN SELECT DISTINCT store_id FROM catalog.offer_publication_signals
  WHERE transaction_id=txid_current() ORDER BY store_id LOOP
  PERFORM catalog.lock_store_offer_publication(store);
 END LOOP;
 INSERT INTO catalog.offer_publications(item_id,store_id,first_public_at)
 SELECT candidate.id,candidate.store_id,clock_timestamp() FROM (
  SELECT DISTINCT i.id,i.store_id FROM catalog.offer_publication_signals s
  JOIN catalog.store_items i ON i.store_id=s.store_id AND (s.item_id=0 OR i.id=s.item_id)
  WHERE s.transaction_id=txid_current()
   AND NOT EXISTS(SELECT FROM catalog.offer_publications p WHERE p.item_id=i.id)
   AND catalog.offer_publicly_visible(i.id)
 ) candidate ON CONFLICT(item_id) DO NOTHING;
 DELETE FROM catalog.offer_publication_signals WHERE transaction_id=txid_current();
 RETURN NULL;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.flush_offer_publications() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.observe_public_offer() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE store bigint; root uuid; target bigint;
BEGIN
 IF TG_TABLE_SCHEMA='catalog' THEN
  PERFORM catalog.signal_offer_publication(NEW.id);
 ELSIF TG_TABLE_NAME='store_drafts' OR TG_TABLE_NAME='store_availability' THEN
  PERFORM catalog.signal_store_offer_publications(NEW.store_id);
 ELSIF TG_TABLE_NAME='merchants' THEN
  FOR store IN SELECT store_id FROM merchants.store_owners WHERE merchant_id=NEW.id ORDER BY store_id LOOP
   PERFORM catalog.signal_store_offer_publications(store);
  END LOOP;
 ELSIF TG_TABLE_NAME='store_branches' THEN
  PERFORM catalog.signal_store_offer_publications(NEW.store_id);
 ELSIF TG_TABLE_SCHEMA='geography' THEN
  FOR store IN SELECT DISTINCT b.store_id FROM merchants.store_branches b
   JOIN geography.service_areas a ON a.id=b.service_area_id
   WHERE (TG_TABLE_NAME='cities' AND a.city_id=NEW.id)
      OR (TG_TABLE_NAME='service_areas' AND a.id=NEW.id)
   ORDER BY b.store_id
  LOOP PERFORM catalog.signal_store_offer_publications(store); END LOOP;
 ELSE
  IF TG_TABLE_NAME='stock' THEN
   IF TG_OP='DELETE' THEN root:=coalesce(OLD.parent_stock_id,OLD.id);
   ELSE root:=coalesce(NEW.parent_stock_id,NEW.id); END IF;
  ELSE
   IF TG_OP='DELETE' THEN SELECT coalesce(parent_stock_id,id) INTO root FROM inventory.stock WHERE id=OLD.stock_id;
   ELSE SELECT coalesce(parent_stock_id,id) INTO root FROM inventory.stock WHERE id=NEW.stock_id; END IF;
  END IF;
  FOR target IN SELECT id FROM catalog.store_items WHERE stock_id=root ORDER BY id LOOP
   PERFORM catalog.signal_offer_publication(target);
  END LOOP;
  -- A stock change can overlap creation of its first Offer.
  IF NOT EXISTS(SELECT FROM catalog.store_items WHERE stock_id=root) THEN
   FOR store IN SELECT k.store_id FROM inventory.stock s JOIN catalog.store_skus k ON k.id=s.sku_id
    WHERE s.id=root LOOP PERFORM catalog.signal_store_offer_publications(store); END LOOP;
  END IF;
 END IF;
 RETURN NULL;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.observe_public_offer() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION catalog.lock_orderable_offer(target bigint) RETURNS boolean
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE store bigint; root uuid; sku uuid;
BEGIN
 SELECT store_id,stock_id,sku_id INTO store,root,sku FROM catalog.store_items WHERE id=target;
 IF NOT FOUND THEN RETURN false; END IF;
 -- Match checkout's Store, stock, offer order. NOWAIT avoids waiting while a
 -- publication or inventory writer holds an earlier lock.
 PERFORM d.store_id FROM merchants.store_drafts d
  JOIN merchants.store_owners o ON o.store_id=d.store_id
  JOIN merchants.merchants m ON m.id=o.merchant_id
  JOIN merchants.store_availability a ON a.store_id=d.store_id
  WHERE d.store_id=store FOR SHARE OF d,o,m,a NOWAIT;
 IF NOT FOUND THEN RETURN false; END IF;
 PERFORM id FROM inventory.stock WHERE id=root ORDER BY id FOR SHARE NOWAIT;
 PERFORM id FROM inventory.stock WHERE parent_stock_id=root ORDER BY id FOR SHARE NOWAIT;
 PERFORM id FROM catalog.store_items WHERE id=target AND store_id=store AND stock_id=root AND sku_id=sku
  FOR SHARE NOWAIT;
 IF NOT FOUND THEN RETURN false; END IF;
 PERFORM id FROM merchants.stores WHERE id=store FOR SHARE NOWAIT;
 PERFORM b.id FROM merchants.store_branches b WHERE b.store_id=store ORDER BY b.id FOR SHARE NOWAIT;
 PERFORM service_area_id FROM merchants.store_service_areas WHERE store_id=store ORDER BY service_area_id FOR SHARE NOWAIT;
 PERFORM sa.id FROM geography.service_areas sa WHERE sa.id IN (
  SELECT service_area_id FROM merchants.store_branches WHERE store_id=store
  UNION SELECT service_area_id FROM merchants.store_service_areas WHERE store_id=store
 ) ORDER BY sa.id FOR SHARE NOWAIT;
 PERFORM c.id FROM geography.cities c WHERE c.id IN (
  SELECT city_id FROM geography.service_areas WHERE id IN (
   SELECT service_area_id FROM merchants.store_branches WHERE store_id=store
   UNION SELECT service_area_id FROM merchants.store_service_areas WHERE store_id=store)
  UNION SELECT platform_city_id FROM merchants.store_availability WHERE store_id=store
 ) ORDER BY c.id FOR SHARE NOWAIT;
 PERFORM 1 FROM catalog.store_skus WHERE id=sku FOR SHARE NOWAIT;
 RETURN true;
EXCEPTION WHEN lock_not_available THEN RETURN false;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION catalog.lock_orderable_offer(target bigint) FROM PUBLIC;
