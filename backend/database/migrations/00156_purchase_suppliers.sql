-- +goose Up
CREATE TABLE inventory.suppliers (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 request_id uuid NOT NULL UNIQUE,
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 store_id bigint NOT NULL,
 name text NOT NULL CHECK(char_length(name) BETWEEN 1 AND 120 AND name=btrim(name) AND name !~ '[[:cntrl:]]'),
 active boolean NOT NULL DEFAULT true,
 revision bigint NOT NULL DEFAULT 1 CHECK(revision>0),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE UNIQUE INDEX supplier_store_name ON inventory.suppliers(store_id,lower(name));
CREATE INDEX supplier_store_page ON inventory.suppliers(store_id,id);
ALTER TABLE inventory.purchase_orders ADD COLUMN supplier_id uuid REFERENCES inventory.suppliers(id);
REVOKE ALL ON inventory.suppliers FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.supplier_json(s inventory.suppliers) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('id',s.id,'storeId',s.store_id,'requestId',s.request_id,'name',s.name,
  'active',s.active,'revision',s.revision::text);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.supplier_json(inventory.suppliers) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.create_supplier(subject uuid,target_store bigint,request_key uuid,supplier_name text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; s inventory.suppliers%ROWTYPE;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000' OR supplier_name IS NULL OR
 char_length(supplier_name) NOT BETWEEN 1 AND 120 OR supplier_name<>btrim(supplier_name) OR supplier_name ~ '[[:cntrl:]]'
 THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.supplier:'||request_key::text,0));
 SELECT * INTO s FROM inventory.suppliers WHERE request_id=request_key;
 IF FOUND THEN
  IF (s.actor_id,s.store_id,s.name) IS DISTINCT FROM (actor,target_store,supplier_name) THEN RETURN '409'::jsonb; END IF;
  RETURN inventory.supplier_json(s);
 END IF;
 INSERT INTO inventory.suppliers(request_id,actor_id,store_id,name) VALUES(request_key,actor,target_store,supplier_name)
 RETURNING * INTO s;
 RETURN inventory.supplier_json(s);
EXCEPTION WHEN unique_violation THEN RETURN '409'::jsonb;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.create_supplier(uuid,bigint,uuid,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.create_supplier(uuid,bigint,uuid,text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.supplier_page(subject uuid,target_store bigint,after_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 RETURN coalesce((SELECT jsonb_agg(inventory.supplier_json(s::inventory.suppliers) ORDER BY s.id)
  FROM (SELECT * FROM inventory.suppliers WHERE store_id=target_store AND (after_id IS NULL OR id>after_id)
   ORDER BY id LIMIT 100) s),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.supplier_page(uuid,bigint,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.supplier_page(uuid,bigint,uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.set_supplier_active(subject uuid,target_store bigint,supplier uuid,expected bigint,enabled boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE s inventory.suppliers%ROWTYPE;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 IF expected IS NULL OR expected<1 OR expected=9223372036854775807 OR enabled IS NULL THEN RETURN '400'::jsonb; END IF;
 SELECT * INTO s FROM inventory.suppliers WHERE id=supplier AND store_id=target_store FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF s.revision=expected+1 AND s.active=enabled THEN RETURN inventory.supplier_json(s); END IF;
 IF s.revision<>expected THEN RETURN '409'::jsonb; END IF;
 IF s.active=enabled THEN RETURN inventory.supplier_json(s); END IF;
 UPDATE inventory.suppliers SET active=enabled,revision=revision+1 WHERE id=supplier RETURNING * INTO s;
 RETURN inventory.supplier_json(s);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.set_supplier_active(uuid,bigint,uuid,bigint,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.set_supplier_active(uuid,bigint,uuid,bigint,boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.create_supplier_purchase(subject uuid,target_store bigint,target_offer bigint,request_key uuid,
 supplier uuid,supplier_name text,units integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; s inventory.suppliers%ROWTYPE; p inventory.purchase_orders%ROWTYPE; result jsonb;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.purchase:'||request_key::text,0));
 SELECT * INTO p FROM inventory.purchase_orders WHERE request_id=request_key;
 IF FOUND THEN
  IF (p.actor_id,p.store_id,p.offer_id,p.supplier_id,p.supplier,p.quantity)
   IS DISTINCT FROM (actor,target_store,target_offer,supplier,supplier_name,units) THEN RETURN '409'::jsonb; END IF;
  RETURN jsonb_build_object('id',p.id,'requestId',p.request_id,'storeId',p.store_id,'itemId',p.offer_id,
   'stockId',p.stock_id,'supplier',p.supplier,'quantity',p.quantity,'unit',p.unit,'supplierId',p.supplier_id);
 END IF;
 SELECT * INTO s FROM inventory.suppliers WHERE id=supplier AND store_id=target_store FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF NOT s.active OR s.name IS DISTINCT FROM supplier_name THEN RETURN '409'::jsonb; END IF;
 result:=inventory.create_purchase_order(subject,target_store,target_offer,request_key,supplier_name,units);
 IF jsonb_typeof(result)<>'object' THEN RETURN result; END IF;
 UPDATE inventory.purchase_orders SET supplier_id=create_supplier_purchase.supplier WHERE request_id=create_supplier_purchase.request_key;
 RETURN result||jsonb_build_object('supplierId',supplier);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.create_supplier_purchase(uuid,bigint,bigint,uuid,uuid,text,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.create_supplier_purchase(uuid,bigint,bigint,uuid,uuid,text,integer) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION inventory.create_purchase_order(subject uuid,target_store bigint,target_offer bigint,
 request_key uuid,supplier_name text,units integer)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION inventory.purchase_order_page(subject uuid,target_store bigint,target_offer bigint,before_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
-- +goose Down
-- Preserve supplier and purchase evidence through forward recovery.
