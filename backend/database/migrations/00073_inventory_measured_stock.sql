-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION inventory.guard_fixed_pack_unit() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF NEW.unit IS DISTINCT FROM OLD.unit AND EXISTS
  (SELECT FROM inventory.fixed_sale_packs WHERE stock_id=OLD.id)
 THEN RAISE EXCEPTION 'Fixed sale pack unit cannot change' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.guard_fixed_pack_unit() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.guard_variable_sale_unit() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF NEW.unit IS DISTINCT FROM OLD.unit AND EXISTS (
   SELECT FROM inventory.variable_sale_units WHERE stock_id=coalesce(OLD.parent_stock_id,OLD.id))
 THEN RAISE EXCEPTION 'Variable stock unit cannot change' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.guard_variable_sale_unit() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.measured_base_unit(kind text) RETURNS text
    LANGUAGE sql IMMUTABLE STRICT
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT CASE kind WHEN 'mass' THEN 'غ' WHEN 'volume' THEN 'مل' WHEN 'length' THEN 'مم' END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.measured_base_unit(kind text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.measured_stock_locations(subject uuid, target_store bigint, target_offer bigint) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('storeId',o.store_id,'itemId',o.id,'stockId',s.id,'unit',s.unit,
      'kind',v.kind,'baseUnit',inventory.measured_base_unit(v.kind),'basisBase',v.basis_base,
      'availableQty',s.available_qty,'revision',o.revision::text,
      'branches',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',b.id,'name',b.name,'enabled',b.enabled,
            'availableQty',coalesce(bs.available_qty,0),
            'heldQty',(SELECT coalesce(sum(r.quantity::numeric),0)::text FROM inventory.reservations r
                       WHERE r.stock_id=bs.id AND r.state='held'),
            'countBasis',CASE WHEN bs.id IS NULL THEN NULL ELSE jsonb_build_object('stockId',bs.id,
              'expectedMovement',(SELECT max(m.id)::text FROM inventory.movements m WHERE m.stock_id=bs.id)) END)
          ORDER BY b.name,b.id),'[]'::jsonb)
          FROM merchants.store_branches b
          LEFT JOIN inventory.stock bs ON bs.parent_stock_id=s.id AND bs.branch_id=b.id
          WHERE b.store_id=o.store_id),
      'lastTransfer',(SELECT t.receipt FROM inventory.branch_transfers t WHERE t.stock_id=s.id
               ORDER BY t.sequence_id DESC LIMIT 1))
 FROM catalog.owner_items_all o JOIN catalog.store_items i ON i.id=o.id AND i.store_id=o.store_id
 JOIN inventory.stock s ON s.id=i.stock_id JOIN inventory.variable_sale_units v ON v.stock_id=s.id
 WHERE o.provider_subject=subject AND o.store_id=target_store AND o.id=target_offer;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.measured_stock_locations(subject uuid, target_store bigint, target_offer bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.measured_stock_locations(subject uuid, target_store bigint, target_offer bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.validate_variable_sale_unit() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF NOT EXISTS (SELECT FROM inventory.stock s WHERE s.id=NEW.stock_id
   AND s.parent_stock_id IS NULL AND s.unit=inventory.measured_base_unit(NEW.kind))
   OR EXISTS (SELECT FROM inventory.fixed_sale_packs WHERE stock_id=NEW.stock_id)
 THEN RAISE EXCEPTION 'Invalid variable stock identity' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.validate_variable_sale_unit() FROM PUBLIC;
