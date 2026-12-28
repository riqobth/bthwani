-- +goose Up

-- Episodes describe a physical balance crossing. They retain their original
-- identity even when the offer is subsequently rebound or removed.
CREATE TABLE notifications.reorder_alerts (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY CHECK(id<=9007199254740991),
 stock_id uuid NOT NULL, store_id bigint NOT NULL, item_id bigint NOT NULL,
 unit text NOT NULL, initial_quantity integer NOT NULL CHECK(initial_quantity>=0),
 initial_threshold integer NOT NULL CHECK(initial_threshold>initial_quantity),
 triggered_at timestamptz NOT NULL DEFAULT clock_timestamp(), resolved_at timestamptz
);
CREATE UNIQUE INDEX reorder_one_active ON notifications.reorder_alerts(stock_id) WHERE resolved_at IS NULL;
CREATE INDEX reorder_store_active ON notifications.reorder_alerts(store_id,id DESC) WHERE resolved_at IS NULL;
CREATE TABLE notifications.reorder_alert_reads (
 alert_id bigint NOT NULL REFERENCES notifications.reorder_alerts(id) ON DELETE CASCADE,
 person_id bigint NOT NULL REFERENCES identity.people(id) ON DELETE CASCADE,
 read_at timestamptz NOT NULL DEFAULT clock_timestamp(), PRIMARY KEY(alert_id,person_id)
);

-- Collect all affected locations before acquiring locks in a stable order.
CREATE TABLE notifications.reorder_signals (
 transaction_id bigint NOT NULL, stock_id uuid NOT NULL, PRIMARY KEY(transaction_id,stock_id)
);

-- +goose StatementBegin
CREATE FUNCTION notifications.signal_reorder(target uuid) RETURNS void
 LANGUAGE sql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 INSERT INTO notifications.reorder_signals(transaction_id,stock_id)
 VALUES(txid_current(),target) ON CONFLICT DO NOTHING;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.signal_reorder(target uuid) FROM PUBLIC;


-- +goose StatementBegin
CREATE FUNCTION notifications.flush_reorder_signals() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE target uuid; current_row record; active notifications.reorder_alerts%ROWTYPE;
 tx bigint:=txid_current(); low boolean;
BEGIN
 FOR target IN SELECT stock_id FROM notifications.reorder_signals WHERE transaction_id=tx ORDER BY stock_id LOOP
  PERFORM pg_advisory_xact_lock(hashtextextended('bthwani.reorder:'||target::text,0));
 END LOOP;
 FOR target IN SELECT stock_id FROM notifications.reorder_signals WHERE transaction_id=tx ORDER BY stock_id LOOP
  SELECT s.available_qty,s.unit,t.threshold,i.store_id,i.id AS item_id INTO current_row
  FROM inventory.stock s JOIN inventory.reorder_thresholds t ON t.stock_id=s.id AND t.unit=s.unit
  JOIN catalog.store_items i ON i.stock_id=s.catalog_stock_id
   AND (s.branch_store_id IS NULL OR s.branch_store_id=i.store_id)
  WHERE s.id=target;
  low:=FOUND AND current_row.threshold IS NOT NULL AND current_row.available_qty<current_row.threshold;
  SELECT * INTO active FROM notifications.reorder_alerts WHERE stock_id=target AND resolved_at IS NULL;
  IF FOUND AND (NOT coalesce(low,false) OR
    (active.store_id,active.item_id,active.unit) IS DISTINCT FROM
    (current_row.store_id,current_row.item_id,current_row.unit)) THEN
   UPDATE notifications.reorder_alerts SET resolved_at=clock_timestamp() WHERE id=active.id;
   active.id:=NULL;
  END IF;
  IF coalesce(low,false) AND active.id IS NULL THEN
   INSERT INTO notifications.reorder_alerts(stock_id,store_id,item_id,unit,initial_quantity,initial_threshold)
   VALUES(target,current_row.store_id,current_row.item_id,current_row.unit,current_row.available_qty,current_row.threshold);
  END IF;
 END LOOP;
 DELETE FROM notifications.reorder_signals WHERE transaction_id=tx;
 RETURN NULL;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.flush_reorder_signals() FROM PUBLIC;


-- +goose StatementBegin
CREATE FUNCTION notifications.reorder_alert_json(a notifications.reorder_alerts,actor bigint) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('id',a.id,'storeId',a.store_id,'itemId',a.item_id,'stockId',a.stock_id,
  'title',p.title,'locationName',coalesce(b.name,'المخزون المركزي'),'unit',s.unit,
  'measured',EXISTS(SELECT FROM inventory.variable_sale_units v WHERE v.stock_id=i.stock_id),
  'availableQty',s.available_qty,'threshold',t.threshold,'triggeredAt',a.triggered_at,
  'read',EXISTS(SELECT FROM notifications.reorder_alert_reads r WHERE r.alert_id=a.id AND r.person_id=actor))
 FROM inventory.stock s JOIN inventory.reorder_thresholds t ON t.stock_id=s.id AND t.unit=s.unit
 JOIN catalog.store_items i ON i.stock_id=s.catalog_stock_id AND i.id=a.item_id AND i.store_id=a.store_id
 JOIN catalog.store_skus k ON k.id=i.sku_id JOIN catalog.variants v ON v.id=k.variant_id
 JOIN catalog.products p ON p.id=v.product_id
 LEFT JOIN merchants.store_branches b ON b.store_id=s.branch_store_id AND b.id=s.branch_id
 WHERE s.id=a.stock_id AND a.resolved_at IS NULL AND t.threshold>s.available_qty AND a.unit=s.unit;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.reorder_alert_json(a notifications.reorder_alerts,actor bigint) FROM PUBLIC;


-- +goose StatementBegin
CREATE FUNCTION notifications.owner_reorder_alerts(subject uuid,target_store bigint,before_id bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; items jsonb; next_id bigint;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT coalesce(jsonb_agg(value ORDER BY id DESC) FILTER(WHERE n<=50),'[]'::jsonb),
  CASE WHEN count(*)>50 THEN (array_agg(id ORDER BY id DESC))[50] END INTO items,next_id
 FROM (
  SELECT a.id,notifications.reorder_alert_json(a,actor) value,row_number() OVER(ORDER BY a.id DESC) n
  FROM notifications.reorder_alerts a WHERE a.store_id=target_store AND a.resolved_at IS NULL
   AND (before_id IS NULL OR a.id<before_id) AND notifications.reorder_alert_json(a,actor) IS NOT NULL
  ORDER BY a.id DESC LIMIT 51
 ) page;
 RETURN jsonb_build_object('items',items,'next',next_id);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.owner_reorder_alerts(subject uuid,target_store bigint,before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.owner_reorder_alerts(subject uuid,target_store bigint,before_id bigint) TO scope_runtime;


-- +goose StatementBegin
CREATE FUNCTION notifications.read_reorder_alert(subject uuid,target_store bigint,target bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; a notifications.reorder_alerts%ROWTYPE; result jsonb;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO a FROM notifications.reorder_alerts WHERE id=target AND store_id=target_store FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 result:=notifications.reorder_alert_json(a,actor);
 IF result IS NULL THEN RETURN '409'::jsonb; END IF;
 INSERT INTO notifications.reorder_alert_reads(alert_id,person_id) VALUES(target,actor) ON CONFLICT DO NOTHING;
 RETURN notifications.reorder_alert_json(a,actor);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.read_reorder_alert(subject uuid,target_store bigint,target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.read_reorder_alert(subject uuid,target_store bigint,target bigint) TO scope_runtime;
