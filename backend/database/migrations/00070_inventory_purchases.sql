-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION inventory.cancel_measured_purchase(subject uuid, target_store bigint, target_offer bigint, kind text, order_key uuid, request_key uuid, target_stock uuid, units integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT
  inventory.measured_purchase_matches(target_store,target_offer,kind,order_key,target_stock)
 THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.cancel_purchase_order_record(subject,target_store,target_offer,order_key,request_key,target_stock,units);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.cancel_measured_purchase(subject uuid, target_store bigint, target_offer bigint, kind text, order_key uuid, request_key uuid, target_stock uuid, units integer) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.cancel_measured_purchase(subject uuid, target_store bigint, target_offer bigint, kind text, order_key uuid, request_key uuid, target_stock uuid, units integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.cancel_purchase_order(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, expected_units integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.cancel_purchase_order_record(subject,target_store,target_offer,order_key,request_key,target_stock,expected_units);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.cancel_purchase_order(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, expected_units integer) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.cancel_purchase_order(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, expected_units integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.cancel_purchase_order_record(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, expected_units integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; p inventory.purchase_orders%ROWTYPE; c inventory.purchase_order_cancellations%ROWTYPE; received bigint;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF expected_units IS NULL OR expected_units<1 OR request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO p FROM inventory.purchase_orders WHERE id=order_key AND store_id=target_store
  AND offer_id=target_offer AND stock_id=target_stock FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.purchase-cancel:'||request_key::text,0));
 SELECT * INTO c FROM inventory.purchase_order_cancellations WHERE request_id=request_key;
 IF FOUND THEN
  IF c.order_id<>order_key OR c.quantity<>expected_units OR (c.actor_id IS NOT NULL AND c.actor_id<>actor) THEN RETURN '409'::jsonb; END IF;
 ELSE
  IF EXISTS(SELECT FROM inventory.purchase_order_cancellations WHERE order_id=order_key) THEN RETURN '409'::jsonb; END IF;
  SELECT coalesce(sum(r.quantity),0) INTO received FROM inventory.purchase_order_receipts l
   JOIN inventory.stock_receipts r ON r.request_id=l.receipt_id WHERE l.order_id=order_key;
  IF p.quantity-received<>expected_units THEN RETURN '409'::jsonb; END IF;
  INSERT INTO inventory.purchase_order_cancellations(request_id,order_id,quantity,actor_id)
  VALUES(request_key,order_key,p.quantity-received,actor) RETURNING * INTO c;
 END IF;
 RETURN jsonb_build_object('requestId',c.request_id,'orderId',c.order_id,'stockId',p.stock_id,
  'cancelled',c.quantity,'recordedAt',c.recorded_at);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.cancel_purchase_order_record(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, expected_units integer) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.capture_purchase_kind() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 SELECT v.kind INTO NEW.measured_kind FROM inventory.variable_sale_units v WHERE v.stock_id=NEW.stock_id;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.capture_purchase_kind() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.capture_purchase_unit_epoch() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 PERFORM 1 FROM inventory.stock WHERE id=NEW.stock_id FOR SHARE;
 SELECT coalesce(max(id),0) INTO NEW.stock_unit_epoch FROM inventory.movements
  WHERE stock_id=NEW.stock_id AND kind='unit_recount';
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.capture_purchase_unit_epoch() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.create_measured_purchase(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, supplier uuid, supplier_name text, units integer, expected_stock uuid, expected_epoch bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; prior inventory.purchase_orders%ROWTYPE; s inventory.suppliers%ROWTYPE;
 root uuid; epoch bigint; result jsonb;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF kind IS NULL OR kind NOT IN ('mass','volume','length') OR expected_stock IS NULL OR
  expected_epoch IS NULL OR expected_epoch<0 OR supplier IS NULL OR units IS NULL OR units<1 OR
  request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR
  supplier_name IS NULL OR char_length(supplier_name) NOT BETWEEN 1 AND 120 OR
  supplier_name<>btrim(supplier_name) OR supplier_name ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.purchase:'||request_key::text,0));
 SELECT * INTO prior FROM inventory.purchase_orders WHERE request_id=request_key;
 IF FOUND THEN
  IF (prior.actor_id,prior.store_id,prior.offer_id,prior.stock_id,prior.stock_unit_epoch,
      prior.measured_kind,prior.supplier_id,prior.supplier,prior.quantity)
   IS DISTINCT FROM (actor,target_store,target_offer,expected_stock,expected_epoch,kind,supplier,supplier_name,units)
  THEN RETURN '409'::jsonb; END IF;
  RETURN jsonb_build_object('id',prior.id,'requestId',prior.request_id,'storeId',prior.store_id,
   'itemId',prior.offer_id,'stockId',prior.stock_id,'supplier',prior.supplier,
   'quantity',prior.quantity,'unit',prior.unit,'supplierId',prior.supplier_id);
 END IF;
 SELECT i.stock_id INTO root FROM catalog.store_items i
  JOIN inventory.stock st ON st.id=i.stock_id AND st.parent_stock_id IS NULL
  JOIN inventory.variable_sale_units v ON v.stock_id=st.id AND v.kind=create_measured_purchase.kind
  WHERE i.store_id=target_store AND i.id=target_offer FOR SHARE OF st;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT coalesce(max(m.id),0) INTO epoch FROM inventory.movements m WHERE m.stock_id=root AND m.kind='unit_recount';
 IF (root,epoch) IS DISTINCT FROM (expected_stock,expected_epoch) THEN RETURN '409'::jsonb; END IF;
 SELECT * INTO s FROM inventory.suppliers WHERE id=supplier AND store_id=target_store FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF NOT s.active OR s.name IS DISTINCT FROM supplier_name THEN RETURN '409'::jsonb; END IF;
 result:=inventory.insert_purchase_order(subject,target_store,target_offer,request_key,supplier_name,units);
 IF jsonb_typeof(result) IS DISTINCT FROM 'object' THEN RETURN result; END IF;
 UPDATE inventory.purchase_orders p SET supplier_id=create_measured_purchase.supplier WHERE p.request_id=create_measured_purchase.request_key;
 RETURN result||jsonb_build_object('supplierId',supplier);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.create_measured_purchase(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, supplier uuid, supplier_name text, units integer, expected_stock uuid, expected_epoch bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.create_measured_purchase(subject uuid, target_store bigint, target_offer bigint, kind text, request_key uuid, supplier uuid, supplier_name text, units integer, expected_stock uuid, expected_epoch bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.create_purchase_batch(subject uuid, target_store bigint, request_key uuid, supplier uuid, lines jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
DECLARE actor bigint; s inventory.suppliers%ROWTYPE; b inventory.purchase_batches%ROWTYPE;
 line jsonb; normalized jsonb; result jsonb; item bigint; qty integer; seen bigint[]:='{}';
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR supplier IS NULL OR
  lines IS NULL OR jsonb_typeof(lines)<>'array' THEN RETURN '400'::jsonb; END IF;
 IF jsonb_array_length(lines) NOT BETWEEN 1 AND 50 THEN RETURN '400'::jsonb; END IF;
 FOR line IN SELECT value FROM jsonb_array_elements(lines) LOOP
  IF jsonb_typeof(line)<>'object' THEN RETURN '400'::jsonb; END IF;
  IF (SELECT count(*) FROM jsonb_object_keys(line))<>2 OR
   jsonb_typeof(line->'itemId') IS DISTINCT FROM 'number' OR jsonb_typeof(line->'quantity') IS DISTINCT FROM 'number' OR
   (line->>'itemId') !~ '^[1-9][0-9]{0,15}$' OR (line->>'quantity') !~ '^[1-9][0-9]{0,9}$'
  THEN RETURN '400'::jsonb; END IF;
  IF (line->>'itemId')::numeric>9007199254740991 OR (line->>'quantity')::numeric>2147483647 THEN RETURN '400'::jsonb; END IF;
  item:=(line->>'itemId')::bigint;
  IF item=ANY(seen) THEN RETURN '400'::jsonb; END IF;
  seen:=array_append(seen,item);
 END LOOP;
 SELECT jsonb_agg(value ORDER BY (value->>'itemId')::bigint) INTO normalized FROM jsonb_array_elements(lines);
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.purchase_batch:'||request_key::text,0));
 SELECT * INTO b FROM inventory.purchase_batches WHERE request_id=request_key;
 IF FOUND THEN
  IF (b.actor_id,b.store_id,b.supplier_id,b.lines_input) IS DISTINCT FROM (actor,target_store,supplier,normalized)
  THEN RETURN '409'::jsonb; END IF;
  RETURN inventory.purchase_batch_json(b,false);
 END IF;
 SELECT * INTO s FROM inventory.suppliers WHERE id=supplier AND store_id=target_store FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF NOT s.active THEN RETURN '409'::jsonb; END IF;
 -- The subtransaction rolls back the header and every previous line on any rejected child.
 BEGIN
  INSERT INTO inventory.purchase_batches(request_id,actor_id,store_id,supplier_id,supplier_name,lines_input)
   VALUES(request_key,actor,target_store,s.id,s.name,normalized) RETURNING * INTO b;
  FOR line IN SELECT value FROM jsonb_array_elements(normalized) LOOP
   item:=(line->>'itemId')::bigint; qty:=(line->>'quantity')::integer;
   result:=inventory.create_supplier_purchase(subject,target_store,item,gen_random_uuid(),s.id,s.name,qty);
   IF jsonb_typeof(result) IS DISTINCT FROM 'object' THEN
    RAISE EXCEPTION USING ERRCODE='P0001',MESSAGE=coalesce(result::text,'404');
   END IF;
   INSERT INTO inventory.purchase_batch_lines(batch_id,order_id) VALUES(b.id,(result->>'id')::uuid);
  END LOOP;
 EXCEPTION WHEN raise_exception THEN
  IF SQLERRM IN ('400','404','409') THEN RETURN SQLERRM::jsonb; END IF;
  RAISE;
 END;
 RETURN inventory.purchase_batch_json(b,false);
END;
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.create_purchase_batch(subject uuid, target_store bigint, request_key uuid, supplier uuid, lines jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.create_purchase_batch(subject uuid, target_store bigint, request_key uuid, supplier uuid, lines jsonb) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.create_purchase_order(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier_name text, units integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.insert_purchase_order(subject,target_store,target_offer,request_key,supplier_name,units);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.create_purchase_order(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier_name text, units integer) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.create_purchase_order(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier_name text, units integer) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.insert_purchase_order(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier_name text, units integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; stock uuid; p inventory.purchase_orders%ROWTYPE; unit_name text;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR units IS NULL OR units<1 OR
 supplier_name IS NULL OR char_length(supplier_name) NOT BETWEEN 1 AND 120 OR supplier_name<>btrim(supplier_name) OR supplier_name ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.purchase:'||request_key::text,0));
 SELECT i.stock_id,s.unit INTO stock,unit_name FROM catalog.store_items i JOIN inventory.stock s ON s.id=i.stock_id
 WHERE i.id=target_offer AND i.store_id=target_store AND s.branch_id IS NULL FOR SHARE OF s;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO p FROM inventory.purchase_orders WHERE request_id=request_key;
 IF FOUND THEN
  IF p.supplier_id IS NOT NULL THEN RETURN '409'::jsonb; END IF;
  IF (p.actor_id,p.store_id,p.offer_id,p.stock_id,p.supplier,p.quantity)
   IS DISTINCT FROM (actor,target_store,target_offer,stock,supplier_name,units) THEN RETURN '409'::jsonb; END IF;
 ELSE
  INSERT INTO inventory.purchase_orders(request_id,actor_id,store_id,offer_id,stock_id,supplier,unit,quantity)
  VALUES(request_key,actor,target_store,target_offer,stock,supplier_name,unit_name,units) RETURNING * INTO p;
 END IF;
 RETURN jsonb_build_object('id',p.id,'requestId',p.request_id,'storeId',p.store_id,'itemId',p.offer_id,
 'stockId',p.stock_id,'supplier',p.supplier,'quantity',p.quantity,'unit',p.unit);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.insert_purchase_order(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier_name text, units integer) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.create_reviewed_purchase(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier uuid, supplier_name text, units integer, expected_stock uuid, expected_epoch bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.is_variable_offer(target_store,target_offer) THEN RETURN '404'::jsonb; END IF;
DECLARE actor bigint; prior inventory.purchase_orders%ROWTYPE; stock uuid; epoch bigint;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF expected_stock IS NULL OR expected_epoch IS NULL OR expected_epoch<0 OR supplier IS NULL OR
  request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
 THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.purchase:'||request_key::text,0));
 SELECT * INTO prior FROM inventory.purchase_orders WHERE request_id=request_key;
 IF FOUND THEN
  IF (prior.actor_id,prior.store_id,prior.offer_id,prior.stock_id,prior.stock_unit_epoch)
   IS DISTINCT FROM (actor,target_store,target_offer,expected_stock,expected_epoch) THEN RETURN '409'::jsonb; END IF;
 ELSE
  SELECT s.id INTO stock FROM catalog.store_items i JOIN inventory.stock s ON s.id=i.stock_id
   WHERE i.store_id=target_store AND i.id=target_offer AND s.parent_stock_id IS NULL FOR SHARE OF s;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  SELECT coalesce(max(id),0) INTO epoch FROM inventory.movements WHERE stock_id=stock AND kind='unit_recount';
  IF (stock,epoch) IS DISTINCT FROM (expected_stock,expected_epoch) THEN RETURN '409'::jsonb; END IF;
 END IF;
 RETURN inventory.create_supplier_purchase(subject,target_store,target_offer,request_key,supplier,supplier_name,units);
END;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.create_reviewed_purchase(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier uuid, supplier_name text, units integer, expected_stock uuid, expected_epoch bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.create_reviewed_purchase(subject uuid, target_store bigint, target_offer bigint, request_key uuid, supplier uuid, supplier_name text, units integer, expected_stock uuid, expected_epoch bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.measured_purchase_matches(target_store bigint, target_offer bigint, kind text, order_key uuid, target_stock uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $_$
 SELECT EXISTS(SELECT FROM inventory.purchase_orders p
  JOIN inventory.variable_sale_units v ON v.stock_id=p.stock_id AND v.kind=p.measured_kind
  WHERE p.id=order_key AND p.store_id=target_store AND p.offer_id=target_offer
    AND p.stock_id=target_stock AND p.measured_kind=$3);
$_$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.measured_purchase_matches(target_store bigint, target_offer bigint, kind text, order_key uuid, target_stock uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.measured_purchase_page(subject uuid, target_store bigint, target_offer bigint, kind text, view_name text, order_key uuid, before_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS(
  SELECT FROM catalog.store_items i JOIN inventory.variable_sale_units v ON v.stock_id=i.stock_id
  WHERE i.store_id=target_store AND i.id=target_offer AND v.kind=measured_purchase_page.kind)
 THEN RETURN '404'::jsonb; END IF;
 CASE view_name
  WHEN 'orders' THEN RETURN inventory.purchase_order_history(subject,target_store,target_offer,before_id);
  WHEN 'lots' THEN RETURN inventory.purchase_lot_history(subject,target_store,target_offer,before_id);
  WHEN 'receipts' THEN
   IF NOT EXISTS(SELECT FROM inventory.purchase_orders p WHERE p.id=order_key AND p.store_id=target_store
     AND p.offer_id=target_offer AND p.measured_kind=measured_purchase_page.kind)
   THEN RETURN '404'::jsonb; END IF;
   RETURN inventory.purchase_receipt_history(subject,target_store,target_offer,order_key,before_id);
  WHEN 'rejections' THEN
   IF NOT EXISTS(SELECT FROM inventory.purchase_orders p WHERE p.id=order_key AND p.store_id=target_store
     AND p.offer_id=target_offer AND p.measured_kind=measured_purchase_page.kind)
   THEN RETURN '404'::jsonb; END IF;
   RETURN inventory.purchase_rejection_history(subject,target_store,target_offer,order_key,before_id);
  ELSE RETURN '400'::jsonb;
 END CASE;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.measured_purchase_page(subject uuid, target_store bigint, target_offer bigint, kind text, view_name text, order_key uuid, before_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.measured_purchase_page(subject uuid, target_store bigint, target_offer bigint, kind text, view_name text, order_key uuid, before_id uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.preserve_purchase_identity() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF (NEW.id,NEW.request_id,NEW.actor_id,NEW.store_id,NEW.offer_id,NEW.stock_id,NEW.unit,
     NEW.quantity,NEW.supplier,NEW.stock_unit_epoch,NEW.measured_kind)
 IS DISTINCT FROM
    (OLD.id,OLD.request_id,OLD.actor_id,OLD.store_id,OLD.offer_id,OLD.stock_id,OLD.unit,
     OLD.quantity,OLD.supplier,OLD.stock_unit_epoch,OLD.measured_kind)
 THEN RAISE EXCEPTION 'immutable purchase identity' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.preserve_purchase_identity() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_actor(subject uuid, target_store bigint) RETURNS bigint
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT m.person_id FROM merchants.store_owners o
 JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
 JOIN identity.identity_links l ON l.person_id=m.person_id
 JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
 WHERE o.store_id=target_store AND l.provider_subject=subject FOR SHARE OF o,m,l,g
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.purchase_actor(subject uuid, target_store bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_batch_json(b inventory.purchase_batches, progress boolean) RETURNS jsonb
    LANGUAGE sql
    SET search_path TO 'pg_catalog'
    AS $$
 SELECT jsonb_build_object('id',b.id,'requestId',b.request_id,'storeId',b.store_id,
 'supplierId',b.supplier_id,'supplier',b.supplier_name,'lines',coalesce((
  SELECT jsonb_agg(jsonb_build_object('orderId',p.id,'itemId',p.offer_id,'stockId',p.stock_id,
   'quantity',p.quantity,'unit',p.unit,'received',CASE WHEN progress THEN coalesce((
    SELECT sum(r.quantity) FROM inventory.purchase_order_receipts l
    JOIN inventory.stock_receipts r ON r.request_id=l.receipt_id WHERE l.order_id=p.id),0) ELSE 0 END,
   'cancelled',CASE WHEN progress THEN coalesce((SELECT c.quantity FROM inventory.purchase_order_cancellations c WHERE c.order_id=p.id),0) ELSE 0 END)
   ORDER BY p.offer_id)
  FROM inventory.purchase_batch_lines l JOIN inventory.purchase_orders p ON p.id=l.order_id WHERE l.batch_id=b.id
 ),'[]'::jsonb));
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.purchase_batch_json(b inventory.purchase_batches, progress boolean) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_batch_page(subject uuid, target_store bigint, before_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE boundary inventory.purchase_batches%ROWTYPE;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF before_id IS NOT NULL THEN
  SELECT * INTO boundary FROM inventory.purchase_batches WHERE id=before_id AND store_id=target_store;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 END IF;
 RETURN coalesce((SELECT jsonb_agg(inventory.purchase_batch_json(r::inventory.purchase_batches,true) ORDER BY r.created_at DESC,r.id DESC)
  FROM (SELECT * FROM inventory.purchase_batches WHERE store_id=target_store AND
   (before_id IS NULL OR (created_at,id)<(boundary.created_at,boundary.id))
   ORDER BY created_at DESC,id DESC LIMIT 50) r),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.purchase_batch_page(subject uuid, target_store bigint, before_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.purchase_batch_page(subject uuid, target_store bigint, before_id uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_order_history(subject uuid, target_store bigint, target_offer bigint, before_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb; boundary inventory.purchase_orders%ROWTYPE;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR NOT EXISTS
 (SELECT FROM catalog.store_items WHERE id=target_offer AND store_id=target_store) THEN RETURN '404'::jsonb; END IF;
 IF before_id IS NOT NULL THEN
  SELECT * INTO boundary FROM inventory.purchase_orders WHERE id=before_id AND store_id=target_store AND offer_id=target_offer;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 END IF;
 SELECT coalesce(jsonb_agg(row_data ORDER BY created_at DESC,id DESC),'[]'::jsonb) INTO result FROM (
  SELECT p.id,p.created_at,jsonb_build_object('id',p.id,'requestId',p.request_id,'storeId',p.store_id,
  'itemId',p.offer_id,'stockId',p.stock_id,'supplier',p.supplier,'quantity',p.quantity,'unit',p.unit,
  'cancelled',coalesce((SELECT c.quantity FROM inventory.purchase_order_cancellations c WHERE c.order_id=p.id),0),
  'received',coalesce((SELECT sum(r.quantity) FROM inventory.purchase_order_receipts l
   JOIN inventory.stock_receipts r ON r.request_id=l.receipt_id WHERE l.order_id=p.id),0)) || CASE WHEN p.supplier_id IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('supplierId',p.supplier_id) END row_data
  FROM inventory.purchase_orders p JOIN inventory.stock s ON s.id=p.stock_id
  WHERE p.store_id=target_store AND p.offer_id=target_offer
   AND (before_id IS NULL OR (p.created_at,p.id)<(boundary.created_at,boundary.id))
  ORDER BY p.created_at DESC,p.id DESC LIMIT 100
 ) rows;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.purchase_order_history(subject uuid, target_store bigint, target_offer bigint, before_id uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION inventory.purchase_order_page(subject uuid, target_store bigint, target_offer bigint, before_id uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL OR inventory.is_variable_offer(target_store,target_offer)
 THEN RETURN '404'::jsonb; END IF;
 RETURN inventory.purchase_order_history(subject,target_store,target_offer,before_id);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.purchase_order_page(subject uuid, target_store bigint, target_offer bigint, before_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION inventory.purchase_order_page(subject uuid, target_store bigint, target_offer bigint, before_id uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.apply_purchase_order_receipt(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM inventory.purchase_orders WHERE id=order_key AND store_id=target_store
  AND offer_id=target_offer AND stock_id=target_stock FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.receipt:'||request_key::text,0));
 IF EXISTS(SELECT FROM inventory.purchase_receipt_lots WHERE receipt_id=request_key) THEN RETURN '409'::jsonb; END IF;
 RETURN inventory.receive_purchase_order_base(subject,target_store,target_offer,order_key,request_key,target_stock,branch,units,delivery_reference);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.apply_purchase_order_receipt(subject uuid, target_store bigint, target_offer bigint, order_key uuid, request_key uuid, target_stock uuid, branch uuid, units integer, delivery_reference text) FROM PUBLIC;
