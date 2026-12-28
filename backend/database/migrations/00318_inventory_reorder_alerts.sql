-- +goose Up

CREATE TABLE inventory.reorder_thresholds (
 stock_id uuid PRIMARY KEY REFERENCES inventory.stock(id) ON DELETE CASCADE,
 unit text NOT NULL CHECK(char_length(unit) BETWEEN 1 AND 40),
 threshold integer CHECK(threshold>0),
 revision bigint NOT NULL CHECK(revision>0)
);


-- +goose StatementBegin
CREATE FUNCTION inventory.observe_reorder_stock() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF TG_OP='DELETE' THEN
  IF EXISTS(SELECT FROM notifications.reorder_alerts WHERE stock_id=OLD.id AND resolved_at IS NULL) THEN
   PERFORM notifications.signal_reorder(OLD.id);
  END IF;
  RETURN NULL;
 END IF;
 IF TG_OP='UPDATE' AND NEW.unit IS DISTINCT FROM OLD.unit THEN
  -- Keep the revision even when the setting was already disabled. A unit
  -- changing away and back cannot revive an earlier edit.
  UPDATE inventory.reorder_thresholds SET unit=NEW.unit,threshold=NULL,revision=revision+1 WHERE stock_id=NEW.id;
 END IF;
 IF EXISTS(SELECT FROM inventory.reorder_thresholds WHERE stock_id=NEW.id) THEN
  PERFORM notifications.signal_reorder(NEW.id);
 END IF;
 RETURN NULL;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.observe_reorder_stock() FROM PUBLIC;


-- +goose StatementBegin
CREATE FUNCTION inventory.observe_reorder_threshold() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF TG_OP='DELETE' THEN PERFORM notifications.signal_reorder(OLD.stock_id);
 ELSE PERFORM notifications.signal_reorder(NEW.stock_id); END IF;
 RETURN NULL;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.observe_reorder_threshold() FROM PUBLIC;


-- +goose StatementBegin
CREATE FUNCTION inventory.reorder_location(s inventory.stock) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('stockId',s.id,'branchId',s.branch_id,
  'name',coalesce(b.name,'المخزون المركزي'),'enabled',coalesce(b.enabled,true),
  'unit',s.unit,'availableQty',s.available_qty,'threshold',t.threshold,'revision',coalesce(t.revision,0)::text)
 FROM (SELECT 1) base LEFT JOIN merchants.store_branches b ON b.store_id=s.branch_store_id AND b.id=s.branch_id
 LEFT JOIN inventory.reorder_thresholds t ON t.stock_id=s.id;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.reorder_location(s inventory.stock) FROM PUBLIC;


-- +goose StatementBegin
CREATE FUNCTION inventory.owner_reorder_locations(subject uuid, target_store bigint, target_item bigint, after_id uuid) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE root inventory.stock%ROWTYPE; branches jsonb; next_id uuid;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT s.* INTO root FROM catalog.store_items i JOIN inventory.stock s ON s.id=i.stock_id
 WHERE i.store_id=target_store AND i.id=target_item;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT coalesce(jsonb_agg(inventory.reorder_location(s) ORDER BY (s).id) FILTER(WHERE n<=50),'[]'::jsonb),
  CASE WHEN count(*)>50 THEN (array_agg((s).id ORDER BY (s).id))[50] END
 INTO branches,next_id FROM (
  SELECT st AS s,row_number() OVER(ORDER BY st.id) n FROM inventory.stock st
  WHERE st.parent_stock_id=root.id AND st.branch_store_id=target_store AND (after_id IS NULL OR st.id>after_id)
  ORDER BY st.id LIMIT 51
 ) page;
 RETURN jsonb_build_object('storeId',target_store,'itemId',target_item,'central',inventory.reorder_location(root),
  'branches',branches,'next',next_id);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.owner_reorder_locations(subject uuid, target_store bigint, target_item bigint, after_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.owner_reorder_locations(subject uuid, target_store bigint, target_item bigint, after_id uuid) TO scope_runtime;


-- +goose StatementBegin
CREATE FUNCTION inventory.owner_reorder_threshold(subject uuid,target_store bigint,target_item bigint,target_stock uuid, expected bigint,expected_unit text,desired integer,writing boolean) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE s inventory.stock%ROWTYPE; t inventory.reorder_thresholds%ROWTYPE; root uuid; location jsonb;
BEGIN
 IF writing AND (expected IS NULL OR expected<0 OR expected>=9223372036854775807 OR
  expected_unit IS NULL OR char_length(expected_unit) NOT BETWEEN 1 AND 40 OR desired<=0)
 THEN RETURN '400'::jsonb; END IF;
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT stock_id INTO root FROM catalog.store_items WHERE store_id=target_store AND id=target_item;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF NOT writing THEN
  SELECT inventory.reorder_location(st) INTO location FROM inventory.stock st
  JOIN catalog.store_items i ON i.stock_id=st.catalog_stock_id
  WHERE i.store_id=target_store AND i.id=target_item AND st.id=target_stock
   AND (st.branch_store_id IS NULL OR st.branch_store_id=target_store);
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  RETURN jsonb_build_object('storeId',target_store,'itemId',target_item,'location',location);
 END IF;
 -- Existing stock writers lock stock before the offer revision.
 SELECT * INTO s FROM inventory.stock WHERE id=target_stock AND catalog_stock_id=root
  AND (branch_store_id IS NULL OR branch_store_id=target_store) FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM catalog.store_items WHERE id=target_item AND store_id=target_store AND stock_id=root FOR SHARE;
 IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
 SELECT * INTO t FROM inventory.reorder_thresholds WHERE stock_id=target_stock;
 IF writing THEN
  IF coalesce(t.revision,0)<>expected OR s.unit<>expected_unit THEN RETURN '409'::jsonb; END IF;
  IF t.threshold IS DISTINCT FROM desired THEN
   INSERT INTO inventory.reorder_thresholds(stock_id,unit,threshold,revision) VALUES(s.id,s.unit,desired,1)
   ON CONFLICT(stock_id) DO UPDATE SET threshold=excluded.threshold,unit=excluded.unit,
    revision=inventory.reorder_thresholds.revision+1;
  END IF;
 END IF;
 RETURN jsonb_build_object('storeId',target_store,'itemId',target_item,'location',inventory.reorder_location(s));
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.owner_reorder_threshold(subject uuid,target_store bigint,target_item bigint,target_stock uuid, expected bigint,expected_unit text,desired integer,writing boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.owner_reorder_threshold(subject uuid,target_store bigint,target_item bigint,target_stock uuid, expected bigint,expected_unit text,desired integer,writing boolean) TO scope_runtime;
