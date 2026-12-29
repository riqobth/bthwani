-- +goose Up

CREATE TABLE notifications.lot_expiry_preferences (
 person_id bigint NOT NULL REFERENCES identity.people(id) ON DELETE CASCADE,
 store_id bigint NOT NULL REFERENCES merchants.stores(id) ON DELETE CASCADE,
 days integer CHECK(days BETWEEN 1 AND 90),
 revision bigint NOT NULL CHECK(revision>0),
 PRIMARY KEY(person_id,store_id)
);
CREATE TABLE notifications.lot_expiry_reads (
 person_id bigint NOT NULL REFERENCES identity.people(id) ON DELETE CASCADE,
 balance_id uuid NOT NULL REFERENCES inventory.stock_lot_balances(id) ON DELETE CASCADE,
 expires_on date NOT NULL,
 read_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(person_id,balance_id,expires_on)
);

-- +goose StatementBegin
CREATE FUNCTION notifications.lot_expiry_preference(subject uuid, target_store bigint, expected bigint, desired integer, writing boolean) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; p notifications.lot_expiry_preferences%ROWTYPE;
BEGIN
 IF writing AND (expected IS NULL OR expected<0 OR expected>=9223372036854775807 OR
  (desired IS NOT NULL AND desired NOT BETWEEN 1 AND 90)) THEN RETURN '400'::jsonb; END IF;
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF writing THEN
  PERFORM pg_advisory_xact_lock(hashtextextended('bthwani.lot-expiry:'||actor::text||':'||target_store::text,0));
  SELECT * INTO p FROM notifications.lot_expiry_preferences WHERE person_id=actor AND store_id=target_store;
  IF coalesce(p.revision,0)<>expected THEN
   IF p.revision=expected+1 AND p.days IS NOT DISTINCT FROM desired THEN
    RETURN jsonb_build_object('days',p.days,'revision',p.revision::text);
   END IF;
   RETURN '409'::jsonb;
  END IF;
  INSERT INTO notifications.lot_expiry_preferences(person_id,store_id,days,revision)
  VALUES(actor,target_store,desired,expected+1)
  ON CONFLICT(person_id,store_id) DO UPDATE SET days=excluded.days,revision=excluded.revision
  RETURNING * INTO p;
 ELSE
  SELECT * INTO p FROM notifications.lot_expiry_preferences WHERE person_id=actor AND store_id=target_store;
 END IF;
 RETURN jsonb_build_object('days',p.days,'revision',coalesce(p.revision,0)::text);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.lot_expiry_preference(subject uuid, target_store bigint, expected bigint, desired integer, writing boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.lot_expiry_preference(subject uuid, target_store bigint, expected bigint, desired integer, writing boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.lot_expiry_rows(actor bigint,target_store bigint,after_id uuid) RETURNS TABLE(balance_id uuid,value jsonb) LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT b.id,jsonb_build_object('balanceId',b.id,'lotId',l.id,'stockId',s.id,'itemId',i.id,
  'title',p.title,'locationName',coalesce(br.name,'المخزون المركزي'),'unit',s.unit,
  'code',l.code,'expiresOn',to_char(l.expires_on,'YYYY-MM-DD'),'quantity',b.quantity,
  'measured',EXISTS(SELECT FROM inventory.variable_sale_units v WHERE v.stock_id=i.stock_id),
  'read',EXISTS(SELECT FROM notifications.lot_expiry_reads r WHERE r.person_id=actor AND r.balance_id=b.id AND r.expires_on=l.expires_on))
 FROM notifications.lot_expiry_preferences pref
 JOIN catalog.store_items i ON i.store_id=pref.store_id
 JOIN inventory.stock s ON s.catalog_stock_id=i.stock_id AND (s.branch_store_id IS NULL OR s.branch_store_id=i.store_id)
 JOIN inventory.stock_lot_balances b ON b.stock_id=s.id AND b.quantity>0
 JOIN inventory.stock_lots l ON l.id=b.lot_id AND l.unit=s.unit
 JOIN catalog.store_skus k ON k.id=i.sku_id JOIN catalog.variants v ON v.id=k.variant_id
 JOIN catalog.products p ON p.id=v.product_id
 LEFT JOIN merchants.store_branches br ON br.store_id=s.branch_store_id AND br.id=s.branch_id
 WHERE pref.person_id=actor AND pref.store_id=target_store AND pref.days IS NOT NULL
  AND l.expires_on<=timezone('Asia/Aden',statement_timestamp())::date+pref.days
  AND (after_id IS NULL OR b.id>after_id);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.lot_expiry_rows(actor bigint,target_store bigint,after_id uuid) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION notifications.owner_lot_expiry_alerts(subject uuid,target_store bigint,after_id uuid) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; items jsonb; next_id uuid;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT coalesce(jsonb_agg(value ORDER BY balance_id) FILTER(WHERE n<=50),'[]'::jsonb),
  CASE WHEN count(*)>50 THEN (array_agg(balance_id ORDER BY balance_id))[50] END INTO items,next_id
 FROM (SELECT balance_id,value,row_number() OVER(ORDER BY balance_id) n
  FROM notifications.lot_expiry_rows(actor,target_store,after_id) ORDER BY balance_id LIMIT 51) page;
 RETURN jsonb_build_object('items',items,'next',next_id);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.owner_lot_expiry_alerts(subject uuid,target_store bigint,after_id uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.owner_lot_expiry_alerts(subject uuid,target_store bigint,after_id uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.read_lot_expiry_alert(subject uuid,target_store bigint,target_balance uuid,expiry date) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; value jsonb;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT r.value INTO value FROM notifications.lot_expiry_rows(actor,target_store,NULL) r
 WHERE r.balance_id=target_balance AND r.value->>'expiresOn'=to_char(expiry,'YYYY-MM-DD');
 IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
 INSERT INTO notifications.lot_expiry_reads(person_id,balance_id,expires_on)
 VALUES(actor,target_balance,expiry) ON CONFLICT DO NOTHING;
 RETURN jsonb_set(value,'{read}','true'::jsonb);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.read_lot_expiry_alert(subject uuid,target_store bigint,target_balance uuid,expiry date) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.read_lot_expiry_alert(subject uuid,target_store bigint,target_balance uuid,expiry date) TO scope_runtime;
