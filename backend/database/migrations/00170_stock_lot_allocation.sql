-- +goose Up
-- Existing stock remains unallocated. Only new lot receipts establish a balance.
CREATE TABLE inventory.stock_lots (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 root_stock_id uuid NOT NULL REFERENCES inventory.stock(id),
 code text NOT NULL,
 expires_on date,
 unit text NOT NULL,
 UNIQUE(root_stock_id,code,unit)
);
CREATE TABLE inventory.stock_lot_balances (
 id uuid NOT NULL UNIQUE DEFAULT gen_random_uuid(),
 stock_id uuid NOT NULL REFERENCES inventory.stock(id),
 lot_id uuid NOT NULL REFERENCES inventory.stock_lots(id),
 quantity integer NOT NULL CHECK(quantity>=0),
 PRIMARY KEY(stock_id,lot_id)
);
CREATE TABLE inventory.reservation_lot_allocations (
 order_id bigint NOT NULL,
 stock_id uuid NOT NULL,
 lots jsonb NOT NULL CHECK(jsonb_typeof(lots)='array'),
 PRIMARY KEY(order_id,stock_id),
 FOREIGN KEY(order_id,stock_id) REFERENCES inventory.reservations(order_id,stock_id)
);
CREATE TABLE inventory.shipment_lot_balances (
 shipment_id uuid NOT NULL REFERENCES inventory.stock_shipments(id),
 lot_id uuid NOT NULL REFERENCES inventory.stock_lots(id),
 quantity integer NOT NULL CHECK(quantity>=0),
 PRIMARY KEY(shipment_id,lot_id)
);
REVOKE ALL ON inventory.stock_lots,inventory.stock_lot_balances,
 inventory.reservation_lot_allocations,inventory.shipment_lot_balances FROM PUBLIC,scope_runtime;

-- The stock row is locked by each caller. Unallocated units are the difference
-- between the original available quantity and the sum of recorded lot balances.
-- +goose StatementBegin
CREATE FUNCTION inventory.take_stock_lots(stock uuid,units integer,original integer,allow_expired boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE entry record; tracked bigint; remaining integer:=units; take integer; result jsonb:='[]'::jsonb;
BEGIN
 SELECT coalesce(sum(b.quantity::bigint),0) INTO tracked FROM inventory.stock_lot_balances b WHERE b.stock_id=stock;
 IF units<1 OR original<0 OR tracked>original THEN RAISE EXCEPTION 'inconsistent lot balance' USING ERRCODE='40001'; END IF;
 FOR entry IN SELECT b.lot_id,b.quantity FROM inventory.stock_lot_balances b
  JOIN inventory.stock_lots l ON l.id=b.lot_id WHERE b.stock_id=stock AND b.quantity>0
   AND (allow_expired OR l.expires_on IS NULL OR l.expires_on>=timezone('Asia/Aden',clock_timestamp())::date)
  ORDER BY l.expires_on ASC NULLS LAST,l.id
 LOOP
  EXIT WHEN remaining=0;
  take:=least(remaining,entry.quantity);
  UPDATE inventory.stock_lot_balances SET quantity=quantity-take WHERE stock_id=stock AND lot_id=entry.lot_id;
  result:=result||jsonb_build_array(jsonb_build_object('lotId',entry.lot_id,'quantity',take));
  remaining:=remaining-take;
 END LOOP;
 IF remaining>original-tracked THEN RAISE EXCEPTION 'insufficient eligible stock' USING ERRCODE='40001'; END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.put_stock_lots(stock uuid,lots jsonb)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE entry jsonb;
BEGIN
 FOR entry IN SELECT value FROM jsonb_array_elements(lots) LOOP
  INSERT INTO inventory.stock_lot_balances(stock_id,lot_id,quantity)
  VALUES(stock,(entry->>'lotId')::uuid,(entry->>'quantity')::integer)
  ON CONFLICT(stock_id,lot_id) DO UPDATE SET quantity=inventory.stock_lot_balances.quantity+excluded.quantity;
 END LOOP;
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.record_received_lot() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE r inventory.stock_receipts%ROWTYPE; l uuid; stock_unit text; location uuid;
BEGIN
 SELECT * INTO STRICT r FROM inventory.stock_receipts WHERE request_id=NEW.receipt_id;
 SELECT unit INTO STRICT stock_unit FROM inventory.stock WHERE id=NEW.stock_id;
 location:=coalesce((r.receipt->>'locationStockId')::uuid,NEW.stock_id);
 INSERT INTO inventory.stock_lots(root_stock_id,code,expires_on,unit)
 VALUES(NEW.stock_id,NEW.lot_code,NEW.expires_on,stock_unit)
 ON CONFLICT(root_stock_id,code,unit) DO NOTHING;
 SELECT id INTO STRICT l FROM inventory.stock_lots
 WHERE root_stock_id=NEW.stock_id AND code=NEW.lot_code AND unit=stock_unit AND expires_on IS NOT DISTINCT FROM NEW.expires_on;
 PERFORM inventory.put_stock_lots(location,jsonb_build_array(jsonb_build_object('lotId',l,'quantity',r.quantity)));
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
CREATE TRIGGER purchase_receipt_lot_balance AFTER INSERT ON inventory.purchase_receipt_lots
 FOR EACH ROW EXECUTE FUNCTION inventory.record_received_lot();

-- +goose StatementBegin
CREATE FUNCTION inventory.allocate_reservation_lots() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE original integer; lots jsonb;
BEGIN
 IF TG_OP='INSERT' THEN
  IF NEW.state<>'held' THEN RETURN NEW; END IF;
  SELECT available_qty INTO STRICT original FROM inventory.stock WHERE id=NEW.stock_id;
  lots:=inventory.take_stock_lots(NEW.stock_id,NEW.quantity,original,false);
  INSERT INTO inventory.reservation_lot_allocations VALUES(NEW.order_id,NEW.stock_id,lots);
 ELSIF OLD.state='held' AND NEW.state='released' THEN
  SELECT a.lots INTO lots FROM inventory.reservation_lot_allocations a
   WHERE a.order_id=NEW.order_id AND a.stock_id=NEW.stock_id;
  IF FOUND THEN PERFORM inventory.put_stock_lots(NEW.stock_id,lots); END IF;
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
CREATE TRIGGER reservation_lot_allocation AFTER INSERT OR UPDATE OF state ON inventory.reservations
 FOR EACH ROW EXECUTE FUNCTION inventory.allocate_reservation_lots();

-- Direct transfers update both stock rows before recording their movements.
-- +goose StatementBegin
CREATE FUNCTION inventory.transfer_stock_lots() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE t inventory.branch_transfers%ROWTYPE; destination uuid; lots jsonb;
BEGIN
 IF NEW.kind<>'transfer_out' OR NEW.transfer_id IS NULL THEN RETURN NEW; END IF;
 SELECT * INTO STRICT t FROM inventory.branch_transfers WHERE request_id=NEW.transfer_id;
 destination:=CASE WHEN t.direction='to_branch' THEN t.branch_stock_id ELSE t.stock_id END;
 lots:=inventory.take_stock_lots(NEW.stock_id,NEW.quantity,NEW.available_before,true);
 PERFORM inventory.put_stock_lots(destination,lots);
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
CREATE TRIGGER direct_transfer_lots AFTER INSERT ON inventory.movements
 FOR EACH ROW EXECUTE FUNCTION inventory.transfer_stock_lots();

-- Shipment events own the in-transit allocation, including partial resolutions.
-- +goose StatementBegin
CREATE FUNCTION inventory.shipment_stock_lots() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE s inventory.stock_shipments%ROWTYPE; action text; units integer; original integer;
 lots jsonb; entry jsonb; balance record; remaining integer; take integer; destination uuid;
BEGIN
 SELECT * INTO STRICT s FROM inventory.stock_shipments WHERE id=NEW.shipment_id;
 action:=NEW.intent->>'action'; units:=(NEW.intent->>'units')::integer;
 IF action='dispatch' THEN
  SELECT available_qty INTO STRICT original FROM inventory.stock WHERE id=s.stock_id;
  lots:=inventory.take_stock_lots(s.stock_id,units,original+units,true);
  FOR entry IN SELECT value FROM jsonb_array_elements(lots) LOOP
   INSERT INTO inventory.shipment_lot_balances VALUES(s.id,(entry->>'lotId')::uuid,(entry->>'quantity')::integer);
  END LOOP;
 ELSE
  IF action='return' THEN destination:=s.stock_id;
  ELSIF action='receive' THEN
   SELECT id INTO STRICT destination FROM inventory.stock WHERE parent_stock_id=s.stock_id AND branch_id=s.branch_id;
  END IF;
  remaining:=units; lots:='[]'::jsonb;
  FOR balance IN SELECT b.lot_id,b.quantity FROM inventory.shipment_lot_balances b
   JOIN inventory.stock_lots l ON l.id=b.lot_id WHERE b.shipment_id=s.id AND b.quantity>0
   ORDER BY l.expires_on ASC NULLS LAST,l.id
  LOOP
   EXIT WHEN remaining=0;
   take:=least(remaining,balance.quantity);
   UPDATE inventory.shipment_lot_balances SET quantity=quantity-take
    WHERE shipment_id=s.id AND lot_id=balance.lot_id;
   lots:=lots||jsonb_build_array(jsonb_build_object('lotId',balance.lot_id,'quantity',take));
   remaining:=remaining-take;
  END LOOP;
  IF destination IS NOT NULL THEN PERFORM inventory.put_stock_lots(destination,lots); END IF;
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
CREATE TRIGGER shipment_lot_allocation AFTER INSERT ON inventory.stock_shipment_events
 FOR EACH ROW EXECUTE FUNCTION inventory.shipment_stock_lots();

-- A total-only count cannot establish which recorded lots were missing.
-- Reject a count below the known lot balance until those lots are reconciled.
-- +goose StatementBegin
CREATE FUNCTION inventory.check_lot_recount() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE tracked bigint;
BEGIN
 IF NEW.kind NOT IN ('recount','unit_recount') THEN RETURN NEW; END IF;
 SELECT coalesce(sum(quantity::bigint),0) INTO tracked FROM inventory.stock_lot_balances WHERE stock_id=NEW.stock_id;
 IF tracked>NEW.available_after OR (NEW.kind='unit_recount' AND tracked>0) THEN
  RAISE EXCEPTION 'reconcile recorded lots before changing this stock' USING ERRCODE='40001';
 END IF;
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
CREATE TRIGGER stock_lot_recount_guard AFTER INSERT ON inventory.movements
 FOR EACH ROW EXECUTE FUNCTION inventory.check_lot_recount();

REVOKE ALL ON FUNCTION inventory.take_stock_lots(uuid,integer,integer,boolean),
 inventory.put_stock_lots(uuid,jsonb),inventory.record_received_lot(),inventory.allocate_reservation_lots(),
 inventory.transfer_stock_lots(),inventory.shipment_stock_lots(),inventory.check_lot_recount() FROM PUBLIC,scope_runtime;


CREATE TABLE inventory.stock_lot_adjustments (
 request_id uuid PRIMARY KEY,
 actor_id bigint NOT NULL REFERENCES identity.people(id),
 stock_id uuid NOT NULL REFERENCES inventory.stock(id),
 lot_id uuid NOT NULL REFERENCES inventory.stock_lots(id),
 expected_quantity integer NOT NULL,
 quantity integer NOT NULL CHECK(quantity>0),
 reason text NOT NULL CHECK(reason IN ('expired','damaged','count_difference')),
 result jsonb NOT NULL,
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
REVOKE ALL ON inventory.stock_lot_adjustments FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.saleable_lot_qty(stock uuid,available integer) RETURNS integer
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT (available-coalesce((SELECT sum(b.quantity::bigint) FROM inventory.stock_lot_balances b
  JOIN inventory.stock_lots l ON l.id=b.lot_id WHERE b.stock_id=stock
  AND l.expires_on<timezone('Asia/Aden',statement_timestamp())::date),0))::integer;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.saleable_lot_qty(uuid,integer) FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION inventory.owner_stock_lot_page(subject uuid,target_store bigint,target_offer bigint,before_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE root uuid;
BEGIN
 IF inventory.purchase_actor(subject,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT stock_id INTO root FROM catalog.store_items WHERE store_id=target_store AND id=target_offer;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF before_id IS NOT NULL AND NOT EXISTS(SELECT FROM inventory.stock_lot_balances b
  JOIN inventory.stock_lots l ON l.id=b.lot_id WHERE b.id=before_id AND l.root_stock_id=root)
 THEN RETURN '404'::jsonb; END IF;
 RETURN coalesce((SELECT jsonb_agg(jsonb_build_object('id',b.id,'lotId',l.id,'stockId',b.stock_id,
  'branchId',s.branch_id,'code',l.code,'expiresOn',to_char(l.expires_on,'YYYY-MM-DD'),
  'unit',l.unit,'quantity',b.quantity) ORDER BY b.id DESC)
  FROM (SELECT x.* FROM inventory.stock_lot_balances x JOIN inventory.stock_lots y ON y.id=x.lot_id
   WHERE y.root_stock_id=root AND x.quantity>0 AND (before_id IS NULL OR x.id<before_id)
   ORDER BY x.id DESC LIMIT 100) b
  JOIN inventory.stock_lots l ON l.id=b.lot_id JOIN inventory.stock s ON s.id=b.stock_id),'[]'::jsonb);
END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION inventory.adjust_stock_lot(subject uuid,target_store bigint,target_offer bigint,request_key uuid,
 target_stock uuid,target_lot uuid,expected integer,units integer,reason text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; s inventory.stock%ROWTYPE; b inventory.stock_lot_balances%ROWTYPE;
 prior inventory.stock_lot_adjustments%ROWTYPE; l inventory.stock_lots%ROWTYPE; root uuid; result jsonb;
BEGIN
 actor:=inventory.purchase_actor(subject,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000' OR target_stock IS NULL OR target_lot IS NULL OR
 expected IS NULL OR units IS NULL OR units<1 OR expected<units OR reason IS NULL OR
 reason NOT IN ('expired','damaged','count_difference') THEN RETURN '400'::jsonb; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('inventory.lot-adjustment:'||request_key::text,0));
 SELECT stock_id INTO root FROM catalog.store_items WHERE store_id=target_store AND id=target_offer;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO s FROM inventory.stock WHERE id=target_stock AND (id=root OR parent_stock_id=root) FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO prior FROM inventory.stock_lot_adjustments WHERE request_id=request_key;
 IF FOUND THEN
  IF (prior.actor_id,prior.stock_id,prior.lot_id,prior.expected_quantity,prior.quantity,prior.reason)
   =(actor,target_stock,target_lot,expected,units,reason) AND (prior.result->>'storeId')::bigint=target_store
   AND (prior.result->>'itemId')::bigint=target_offer THEN RETURN prior.result; END IF;
  RETURN '409'::jsonb;
 END IF;
 SELECT * INTO l FROM inventory.stock_lots WHERE id=target_lot AND root_stock_id=root;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO b FROM inventory.stock_lot_balances WHERE stock_id=target_stock AND lot_id=target_lot FOR UPDATE;
 IF NOT FOUND OR b.quantity<>expected OR s.available_qty<units OR s.unit<>l.unit OR
  (reason='expired' AND (l.expires_on IS NULL OR l.expires_on>=timezone('Asia/Aden',clock_timestamp())::date)) OR
  EXISTS(SELECT FROM catalog.store_items WHERE stock_id=root AND revision=9223372036854775807)
 THEN RETURN '409'::jsonb; END IF;
 UPDATE inventory.stock_lot_balances SET quantity=quantity-units WHERE stock_id=target_stock AND lot_id=target_lot;
 PERFORM inventory.recount_available(target_stock,s.unit,s.available_qty-units);
 PERFORM catalog.bump_stock_offer_revisions(root);
 result:=jsonb_build_object('requestId',request_key,'storeId',target_store,'itemId',target_offer,'stockId',target_stock,'lotId',target_lot,
  'quantity',units,'remaining',expected-units,'reason',reason);
 INSERT INTO inventory.stock_lot_adjustments VALUES(request_key,actor,target_stock,target_lot,expected,units,reason,result,clock_timestamp());
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION inventory.owner_stock_lot_page(uuid,bigint,bigint,uuid),
 inventory.adjust_stock_lot(uuid,bigint,bigint,uuid,uuid,uuid,integer,integer,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION inventory.owner_stock_lot_page(uuid,bigint,bigint,uuid),
 inventory.adjust_stock_lot(uuid,bigint,bigint,uuid,uuid,uuid,integer,integer,text) TO scope_runtime;

CREATE OR REPLACE VIEW catalog.public_store_items AS
    SELECT i.id, i.store_id, p.title, i.unit, i.price_minor, i.currency, (s.available_qty-coalesce((SELECT sum(b.quantity::bigint) FROM inventory.stock_lot_balances b JOIN inventory.stock_lots l ON l.id=b.lot_id WHERE b.stock_id=s.id AND l.expires_on<timezone('Asia/Aden',statement_timestamp())::date),0))::integer AS stock_qty
    FROM catalog.store_items i
    JOIN catalog.store_skus k ON k.id = i.sku_id AND k.store_id = i.store_id
    JOIN catalog.variants v ON v.id = k.variant_id AND v.store_id = k.store_id
    JOIN catalog.effective_products p ON p.id = v.product_id AND p.store_id = v.store_id
    JOIN inventory.stock s ON s.id = i.stock_id
    JOIN merchants.store_drafts d ON d.store_id = i.store_id AND d.stage = 'published'
    JOIN merchants.store_owners o ON o.store_id = i.store_id
    JOIN merchants.merchants m ON m.id = o.merchant_id AND m.state = 'active'
    WHERE i.available = true AND (s.available_qty-coalesce((SELECT sum(b.quantity::bigint) FROM inventory.stock_lot_balances b JOIN inventory.stock_lots l ON l.id=b.lot_id WHERE b.stock_id=s.id AND l.expires_on<timezone('Asia/Aden',statement_timestamp())::date),0))::integer > 0;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.public_gtin_catalogue(target bigint, code text, include_pickup boolean)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT coalesce(jsonb_agg(
        jsonb_build_object('id',i.id,'storeId',i.store_id,'title',p.title,'unit',i.unit,
            'priceMinor',i.price_minor,'currency',i.currency,
            'stockQty',CASE WHEN include_pickup THEN greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty) ELSE inventory.saleable_lot_qty(s.id,s.available_qty) END)
        || CASE WHEN include_pickup THEN jsonb_build_object('centralStockQty',inventory.saleable_lot_qty(s.id,s.available_qty),
            'pickupStock',coalesce(b.balances,'[]'::jsonb)) ELSE '{}'::jsonb END
        ORDER BY i.id), '[]'::jsonb)
    FROM catalog.effective_sku_gtins g
    JOIN catalog.store_skus k ON k.id=g.sku_id AND k.store_id=g.store_id
    JOIN catalog.store_items i ON i.sku_id=k.id AND i.store_id=k.store_id AND i.available
    JOIN merchants.direct_stores store ON store.id=i.store_id
    JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
    JOIN catalog.effective_products p ON p.id=v.product_id AND p.store_id=v.store_id
    JOIN inventory.stock s ON s.id=i.stock_id
    CROSS JOIN LATERAL (
        SELECT max(inventory.saleable_lot_qty(located.id,located.available_qty)) AS max_qty,
            jsonb_agg(jsonb_build_object('branchId',located.branch_id,'stockQty',inventory.saleable_lot_qty(located.id,located.available_qty))
                      ORDER BY located.branch_id) AS balances
        FROM inventory.stock located
        JOIN merchants.available_pickup_branches pub ON pub.store_id=located.branch_store_id AND pub.id=located.branch_id
        WHERE include_pickup AND store.pickup_enabled AND located.parent_stock_id=s.id AND inventory.saleable_lot_qty(located.id,located.available_qty)>0
    ) b
    WHERE g.store_id=target AND g.gtin=code AND catalog.valid_gtin(code)
      AND (CASE WHEN include_pickup THEN greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty) ELSE inventory.saleable_lot_qty(s.id,s.available_qty) END)>0;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.public_catalogue_with_pickup(target bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT coalesce(jsonb_agg(jsonb_build_object('id',i.id,'storeId',i.store_id,'title',p.title,
        'unit',i.unit,'priceMinor',i.price_minor,'currency',i.currency,
        'stockQty',greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty),'centralStockQty',inventory.saleable_lot_qty(s.id,s.available_qty),
        'pickupStock',coalesce(b.balances,'[]'::jsonb)) ORDER BY i.id),'[]'::jsonb)
    FROM merchants.direct_stores store
    JOIN catalog.store_items i ON i.store_id=store.id AND i.available
    JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
    JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
    JOIN catalog.effective_products p ON p.id=v.product_id AND p.store_id=v.store_id
    JOIN inventory.stock s ON s.id=i.stock_id
    CROSS JOIN LATERAL (
      SELECT max(inventory.saleable_lot_qty(located.id,located.available_qty)) AS max_qty,
        jsonb_agg(jsonb_build_object('branchId',located.branch_id,'stockQty',inventory.saleable_lot_qty(located.id,located.available_qty))
                  ORDER BY located.branch_id) AS balances
      FROM inventory.stock located
      JOIN merchants.available_pickup_branches pub ON pub.store_id=located.branch_store_id AND pub.id=located.branch_id
      WHERE store.pickup_enabled AND located.parent_stock_id=s.id AND inventory.saleable_lot_qty(located.id,located.available_qty)>0
    ) b
    WHERE store.id=target AND greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty)>0;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION catalog.public_catalogue_page(target bigint, after_id bigint)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT coalesce(jsonb_agg(page.item ORDER BY page.id),'[]'::jsonb)
    FROM (
      SELECT i.id,jsonb_build_object('id',i.id,'storeId',i.store_id,'title',p.title,
        'unit',i.unit,'priceMinor',i.price_minor,'currency',i.currency,
        'stockQty',greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty),'centralStockQty',inventory.saleable_lot_qty(s.id,s.available_qty),
        'pickupStock',coalesce(b.balances,'[]'::jsonb)) AS item
      FROM merchants.direct_stores store
      JOIN catalog.store_items i ON i.store_id=store.id AND i.available
      JOIN catalog.store_skus k ON k.id=i.sku_id AND k.store_id=i.store_id
      JOIN catalog.variants v ON v.id=k.variant_id AND v.store_id=k.store_id
      JOIN catalog.effective_products p ON p.id=v.product_id AND p.store_id=v.store_id
      JOIN inventory.stock s ON s.id=i.stock_id
      CROSS JOIN LATERAL (
        SELECT max(inventory.saleable_lot_qty(located.id,located.available_qty)) AS max_qty,
          jsonb_agg(jsonb_build_object('branchId',located.branch_id,'stockQty',inventory.saleable_lot_qty(located.id,located.available_qty))
                    ORDER BY located.branch_id) AS balances
        FROM inventory.stock located
        JOIN merchants.available_pickup_branches pub ON pub.store_id=located.branch_store_id AND pub.id=located.branch_id
        WHERE store.pickup_enabled AND located.parent_stock_id=s.id AND inventory.saleable_lot_qty(located.id,located.available_qty)>0
      ) b
      WHERE store.id=target AND i.id>after_id AND greatest(inventory.saleable_lot_qty(s.id,s.available_qty),b.max_qty)>0
      ORDER BY i.id LIMIT 24
    ) page;
$$;
-- +goose StatementEnd

-- +goose Down
-- Preserve lot and adjustment evidence through forward recovery.
