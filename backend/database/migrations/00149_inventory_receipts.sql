-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION inventory.receive_branch_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.apply_branch_stock_receipt(subject,target_store,target_offer,request_key,target_stock,branch,units,delivery_reference);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.receive_branch_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.receive_branch_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.apply_branch_stock_receipt(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; parent inventory.stock%ROWTYPE; s inventory.stock%ROWTYPE;
 prior inventory.stock_receipts%ROWTYPE; enabled boolean; resulting bigint; receipt jsonb;
BEGIN
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR target_stock IS NULL OR
  branch IS NULL OR units IS NULL OR units<1 OR delivery_reference IS NULL OR
  char_length(delivery_reference) NOT BETWEEN 1 AND 120 OR delivery_reference<>btrim(delivery_reference) OR
  delivery_reference ~ '[[:cntrl:]]' THEN RETURN '400'::jsonb; END IF;
 SELECT m.person_id INTO actor FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE o.store_id=target_store AND l.provider_subject=subject FOR SHARE OF o,m,l,g;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.receipt:'||request_key::text,0));
 SELECT stock.* INTO parent FROM inventory.stock stock JOIN catalog.store_items i ON i.stock_id=stock.id
 WHERE i.store_id=target_store AND i.id=target_offer AND stock.id=target_stock AND stock.branch_id IS NULL
 FOR UPDATE OF stock;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO prior FROM inventory.stock_receipts WHERE request_id=request_key;
 IF FOUND THEN
  IF (prior.actor_id,prior.store_id,prior.offer_id,prior.quantity,prior.reference,prior.receipt->>'stockId',prior.receipt->>'branchId')
    =(actor,target_store,target_offer,units,delivery_reference,target_stock::text,branch::text)
  THEN RETURN prior.receipt; END IF;
  RETURN '409'::jsonb;
 END IF;
 SELECT b.enabled INTO enabled FROM merchants.store_branches b
 WHERE b.store_id=target_store AND b.id=branch FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF NOT enabled OR EXISTS(SELECT FROM catalog.store_items WHERE stock_id=parent.id AND revision=9223372036854775807)
 THEN RETURN '409'::jsonb; END IF;
 SELECT * INTO s FROM inventory.stock WHERE parent_stock_id=parent.id AND branch_id=branch FOR UPDATE;
 IF s.id IS NULL THEN
  INSERT INTO inventory.stock(sku_id,unit,available_qty,parent_stock_id,branch_store_id,branch_id)
  VALUES(parent.sku_id,parent.unit,0,parent.id,target_store,branch) RETURNING * INTO s;
  INSERT INTO inventory.movements(stock_id,kind,origin,unit,available_after) VALUES(s.id,'opening','native',s.unit,0);
 END IF;
 resulting:=s.available_qty::bigint+units;
 IF resulting>2147483647 OR EXISTS(SELECT FROM inventory.stock_receipts WHERE stock_id=s.id AND reference=delivery_reference)
 THEN RETURN '409'::jsonb; END IF;
 receipt:=jsonb_build_object('requestId',request_key,'storeId',target_store,'itemId',target_offer,'stockId',parent.id,
  'branchId',branch,'locationStockId',s.id,'reference',delivery_reference,'quantity',units,'unit',s.unit,
  'availableBefore',s.available_qty,'availableAfter',resulting);
 INSERT INTO inventory.stock_receipts(request_id,actor_id,store_id,offer_id,stock_id,reference,quantity,receipt)
 VALUES(request_key,actor,target_store,target_offer,s.id,delivery_reference,units,receipt);
 UPDATE inventory.stock SET available_qty=resulting WHERE id=s.id;
 INSERT INTO inventory.movements(stock_id,kind,origin,previous_unit,unit,available_before,available_after,quantity,receipt_id)
 VALUES(s.id,'receive','native',s.unit,s.unit,s.available_qty,resulting,units,request_key);
 PERFORM catalog.bump_stock_offer_revisions(parent.id);
 RETURN receipt;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.apply_branch_stock_receipt(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.receive_measured_stock(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, target_stock uuid, units integer, delivery_reference text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
BEGIN
 IF NOT EXISTS(SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
   WHERE i.store_id=target_store AND i.id=target_offer AND v.kind=$4) THEN RETURN '404'::jsonb; END IF;
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.receipt:'||request_key::text,0));
 IF EXISTS(SELECT FROM inventory.purchase_order_receipts WHERE receipt_id=request_key) THEN RETURN '409'::jsonb; END IF;
 IF EXISTS(SELECT FROM inventory.measured_receipt_lots WHERE receipt_id=request_key)
 THEN RETURN '409'::jsonb; END IF;
 RETURN inventory.apply_stock_receipt(subject,target_store,target_offer,request_key,target_stock,units,delivery_reference);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.receive_measured_stock(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, target_stock uuid, units integer, delivery_reference text) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.receive_measured_stock(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, target_stock uuid, units integer, delivery_reference text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.receive_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, units integer, delivery_reference text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.apply_stock_receipt(subject,target_store,target_offer,request_key,target_stock,units,delivery_reference);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.receive_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, units integer, delivery_reference text) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.receive_stock(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, units integer, delivery_reference text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.apply_stock_receipt(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, units integer, delivery_reference text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; s inventory.stock%ROWTYPE; prior inventory.stock_receipts%ROWTYPE;
 resulting bigint; receipt jsonb;
BEGIN
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR target_stock IS NULL OR
  units IS NULL OR units<1 OR delivery_reference IS NULL OR char_length(delivery_reference) NOT BETWEEN 1 AND 120 OR
  delivery_reference<>btrim(delivery_reference) OR delivery_reference ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
 SELECT m.person_id INTO actor FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE o.store_id=target_store AND l.provider_subject=subject FOR SHARE OF o,m,l,g;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.receipt:'||request_key::text,0));
 SELECT stock.* INTO s FROM inventory.stock stock JOIN catalog.store_items i ON i.stock_id=stock.id
 WHERE i.store_id=target_store AND i.id=target_offer AND stock.id=target_stock AND stock.branch_id IS NULL
 FOR UPDATE OF stock;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO prior FROM inventory.stock_receipts WHERE request_id=request_key;
 IF FOUND THEN
  IF (prior.actor_id,prior.store_id,prior.offer_id,prior.stock_id,prior.quantity,prior.reference)
    =(actor,target_store,target_offer,target_stock,units,delivery_reference) THEN RETURN prior.receipt; END IF;
  RETURN '409'::jsonb;
 END IF;
 resulting:=s.available_qty::bigint+units;
 IF resulting>2147483647 OR EXISTS(SELECT FROM catalog.store_items WHERE stock_id=s.id AND revision=9223372036854775807)
  OR EXISTS(SELECT FROM inventory.stock_receipts WHERE stock_id=s.id AND reference=delivery_reference)
 THEN RETURN '409'::jsonb; END IF;
 receipt:=jsonb_build_object('requestId',request_key,'storeId',target_store,'itemId',target_offer,'stockId',s.id,
  'reference',delivery_reference,'quantity',units,'unit',s.unit,'availableBefore',s.available_qty,'availableAfter',resulting);
 INSERT INTO inventory.stock_receipts(request_id,actor_id,store_id,offer_id,stock_id,reference,quantity,receipt)
 VALUES(request_key,actor,target_store,target_offer,s.id,delivery_reference,units,receipt);
 UPDATE inventory.stock SET available_qty=resulting WHERE id=s.id;
 INSERT INTO inventory.movements(stock_id,kind,origin,previous_unit,unit,available_before,available_after,quantity,receipt_id)
 VALUES(s.id,'receive','native',s.unit,s.unit,s.available_qty,resulting,units,request_key);
 PERFORM catalog.bump_stock_offer_revisions(s.id);
 RETURN receipt;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.apply_stock_receipt(subject uuid, target_store bigint, target_offer bigint, request_key uuid, target_stock uuid, units integer, delivery_reference text) FROM PUBLIC;
