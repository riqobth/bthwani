-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION inventory.owner_lot_count_page(subject uuid, target_store bigint, target_offer bigint, target_stock uuid, after_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE root uuid; s inventory.stock%ROWTYPE; latest bigint; lots jsonb; next_id uuid; loose jsonb;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT stock_id INTO root FROM catalog.store_items WHERE store_id=target_store AND id=target_offer;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM inventory.stock WHERE id=root FOR SHARE;
 SELECT * INTO s FROM inventory.stock WHERE id=target_stock AND (id=root OR parent_stock_id=root) FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT max(id) INTO latest FROM inventory.movements WHERE stock_id=s.id;
 IF latest IS NULL THEN RETURN '409'::jsonb; END IF;
 loose:=inventory.count_lot_quantities(s.id,NULL);
 SELECT coalesce(jsonb_agg(jsonb_build_object('lotId',l.id,'code',l.code,'unit',l.unit,
  'expiresOn',to_char(l.expires_on,'YYYY-MM-DD'))||inventory.count_lot_quantities(s.id,l.id) ORDER BY l.id),'[]'::jsonb)
 INTO lots FROM (
  SELECT l.id FROM inventory.stock_lot_balances b JOIN inventory.stock_lots l ON l.id=b.lot_id
  WHERE b.stock_id=s.id AND l.root_stock_id=root AND l.unit=s.unit AND (after_id IS NULL OR l.id>after_id)
  ORDER BY l.id LIMIT 101
 ) page JOIN inventory.stock_lots l ON l.id=page.id;
 IF jsonb_array_length(lots)>100 THEN lots:=lots-100; next_id:=(lots->99->>'lotId')::uuid; END IF;
 RETURN jsonb_build_object('stockId',s.id,'expectedMovement',latest::text,'unit',s.unit,'branchId',s.branch_id,
  'blocked',inventory.stock_in_delivery_custody(s.id),'untracked',loose,'lots',lots,'next',next_id);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.owner_lot_count_page(subject uuid, target_store bigint, target_offer bigint, target_stock uuid, after_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.owner_lot_count_page(subject uuid, target_store bigint, target_offer bigint, target_stock uuid, after_id uuid) TO scope_runtime;
