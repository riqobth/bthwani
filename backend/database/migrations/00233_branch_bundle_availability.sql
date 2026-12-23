-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION inventory.owner_bundle_availability_at_location(subject uuid,target_store bigint,items bigint[],units integer[],branch uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE matched integer; capacity bigint; enabled boolean;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF items IS NULL OR units IS NULL OR cardinality(items) NOT BETWEEN 1 AND 50
  OR cardinality(items)<>cardinality(units)
  OR (SELECT count(DISTINCT id) FROM unnest(items) id)<>cardinality(items)
  OR EXISTS(SELECT FROM unnest(items,units) r(id,qty)
   WHERE id IS NULL OR id NOT BETWEEN 1 AND 9007199254740991 OR qty IS NULL OR qty NOT BETWEEN 1 AND 10000)
 THEN RETURN '400'::jsonb; END IF;
 IF branch IS NOT NULL THEN
  SELECT b.enabled INTO enabled FROM merchants.store_branches b WHERE b.store_id=target_store AND b.id=branch;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  IF NOT enabled THEN RETURN '409'::jsonb; END IF;
 END IF;
 SELECT count(*)::integer INTO matched FROM catalog.store_items i
  WHERE i.store_id=target_store AND i.available AND i.id=ANY(items);
 IF matched<>cardinality(items) THEN RETURN '409'::jsonb; END IF;
 SELECT min(floor(coalesce(inventory.saleable_lot_qty(loc.id,loc.available_qty),0)::numeric/d.demand))::bigint
 INTO capacity FROM (
  SELECT i.stock_id,sum(r.qty::bigint) AS demand FROM unnest(items,units) r(id,qty)
  JOIN catalog.store_items i ON i.id=r.id AND i.store_id=target_store GROUP BY i.stock_id
 ) d JOIN inventory.stock root ON root.id=d.stock_id
 LEFT JOIN inventory.stock child ON child.parent_stock_id=root.id AND child.branch_id=branch
  AND child.branch_store_id=target_store AND child.unit=root.unit
 LEFT JOIN inventory.stock loc ON loc.id=CASE WHEN branch IS NULL THEN root.id ELSE child.id END;
 IF capacity IS NULL THEN RETURN '409'::jsonb; END IF;
 RETURN jsonb_build_object('maxBundles',greatest(0,capacity));
END;
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION inventory.owner_bundle_availability(subject uuid,target_store bigint,items bigint[],units integer[])
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT inventory.owner_bundle_availability_at_location(subject,target_store,items,units,NULL);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.owner_bundle_availability_at_location(uuid,bigint,bigint[],integer[],uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.owner_bundle_availability_at_location(uuid,bigint,bigint[],integer[],uuid) TO scope_runtime;
-- +goose Down
-- Preserve the central preview contract through forward recovery.
