-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION inventory.owner_bundle_availability(subject uuid, target_store bigint, items bigint[], units integer[])
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE matched integer; capacity bigint;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF items IS NULL OR units IS NULL OR cardinality(items) NOT BETWEEN 1 AND 50
  OR cardinality(items)<>cardinality(units)
  OR (SELECT count(DISTINCT id) FROM unnest(items) id)<>cardinality(items)
  OR EXISTS(SELECT FROM unnest(items,units) r(id,qty)
    WHERE id IS NULL OR id NOT BETWEEN 1 AND 9007199254740991 OR qty IS NULL OR qty NOT BETWEEN 1 AND 10000)
 THEN RETURN '400'::jsonb; END IF;
 SELECT count(*)::integer INTO matched FROM catalog.store_items i
 WHERE i.store_id=target_store AND i.available AND i.id=ANY(items);
 IF matched<>cardinality(items) THEN RETURN '409'::jsonb; END IF;
 SELECT min(floor(greatest(0,inventory.saleable_lot_qty(s.id,s.available_qty))::numeric/d.demand))::bigint
 INTO capacity FROM (
  SELECT i.stock_id,sum(r.qty::bigint) AS demand FROM unnest(items,units) r(id,qty)
  JOIN catalog.store_items i ON i.id=r.id AND i.store_id=target_store
  GROUP BY i.stock_id
 ) d JOIN inventory.stock s ON s.id=d.stock_id;
 IF capacity IS NULL THEN RETURN '409'::jsonb; END IF;
 RETURN jsonb_build_object('maxBundles',capacity);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.owner_bundle_availability(uuid,bigint,bigint[],integer[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.owner_bundle_availability(uuid,bigint,bigint[],integer[]) TO scope_runtime;

-- +goose Down
-- Forward recovery preserves the read-only preview contract.
