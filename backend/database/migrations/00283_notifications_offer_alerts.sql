-- +goose Up
CREATE TABLE notifications.offer_alerts (
 customer_id bigint NOT NULL REFERENCES identity.people(id) ON DELETE CASCADE,
 item_id bigint NOT NULL REFERENCES catalog.store_items(id) ON DELETE CASCADE,
 store_id bigint NOT NULL,
 title text NOT NULL,
 measured boolean NOT NULL,
 start_after bigint NOT NULL DEFAULT 0,
 armed boolean NOT NULL,
 notified_at timestamptz,
 read_at timestamptz,
 PRIMARY KEY(customer_id,item_id),
 CHECK (notified_at IS NULL OR NOT armed),
 CHECK (read_at IS NULL OR notified_at IS NOT NULL)
);
CREATE INDEX offer_alerts_pending ON notifications.offer_alerts(item_id,customer_id) WHERE notified_at IS NULL;

-- Derived physical source observations distinguish stock loss from visibility changes.
CREATE TABLE notifications.offer_alert_stock_state (
 item_id bigint PRIMARY KEY REFERENCES catalog.store_items(id) ON DELETE CASCADE,
 sources jsonb NOT NULL
);

-- Signals are staged per transaction and finalized under ordered offer locks.
-- Subscriber fan-out always runs outside inventory transactions.
CREATE TABLE notifications.offer_alert_signals (
 transaction_id bigint NOT NULL,
 item_id bigint NOT NULL,
 PRIMARY KEY(transaction_id,item_id)
);

CREATE TABLE notifications.offer_alert_events (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 item_id bigint NOT NULL,
 transaction_id bigint NOT NULL,
 in_stock boolean NOT NULL,
 cursor_customer bigint NOT NULL DEFAULT 0,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 attempts integer NOT NULL DEFAULT 0,
 retry_at timestamptz NOT NULL DEFAULT '-infinity',
 UNIQUE(item_id,transaction_id)
);
CREATE INDEX offer_alert_events_item ON notifications.offer_alert_events(item_id,id);

-- +goose StatementBegin
CREATE FUNCTION notifications.record_offer_alert(target bigint) RETURNS void
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 INSERT INTO notifications.offer_alert_signals(transaction_id,item_id)
 VALUES(txid_current(),target) ON CONFLICT DO NOTHING;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.record_offer_alert(target bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION notifications.offer_stock_snapshot(target bigint) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT coalesce(jsonb_object_agg(stock_id::text,jsonb_build_array(sufficient,selectable)),'{}'::jsonb)
 FROM catalog.offer_stock_sources(target);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.offer_stock_snapshot(target bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION notifications.flush_offer_alert_signals() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE target bigint; transaction_key bigint:=txid_current(); previous jsonb; current_sources jsonb;
 available boolean; lost boolean;
BEGIN
 -- Acquire all offer locks in the same order before observing committed stock.
 FOR target IN SELECT item_id FROM notifications.offer_alert_signals
  WHERE transaction_id=transaction_key ORDER BY item_id LOOP
  PERFORM pg_advisory_xact_lock(hashtextextended('bthwani.offer-alert-item:'||target::text,0));
 END LOOP;
 FOR target IN SELECT item_id FROM notifications.offer_alert_signals
  WHERE transaction_id=transaction_key ORDER BY item_id LOOP
  IF EXISTS(SELECT FROM notifications.offer_alerts WHERE item_id=target AND notified_at IS NULL) THEN
   SELECT sources INTO previous FROM notifications.offer_alert_stock_state WHERE item_id=target;
   current_sources:=notifications.offer_stock_snapshot(target);
   SELECT EXISTS(SELECT FROM jsonb_each(current_sources) s WHERE s.value='[true,true]'::jsonb)
    INTO available;
   -- Visibility changes alone cannot arm an alert. Retain a source's prior
   -- selectability throughout its sufficient-stock interval.
   SELECT EXISTS(SELECT FROM jsonb_each(coalesce(previous,'{}'::jsonb)) s
    WHERE s.value->>0='true' AND s.value->>1='true'
     AND coalesce(current_sources->s.key->>0,'false')='false') INTO lost;
   SELECT coalesce(jsonb_object_agg(s.key,jsonb_build_array(
    (s.value->>0)::boolean,(s.value->>1)::boolean OR
     ((s.value->>0)::boolean AND coalesce((previous->s.key->>0)::boolean,false)
       AND coalesce((previous->s.key->>1)::boolean,false)))),'{}'::jsonb)
    INTO current_sources FROM jsonb_each(current_sources) s;
   INSERT INTO notifications.offer_alert_stock_state(item_id,sources) VALUES(target,current_sources)
    ON CONFLICT(item_id) DO UPDATE SET sources=excluded.sources;
   IF available OR lost THEN
    INSERT INTO notifications.offer_alert_events(item_id,transaction_id,in_stock)
     VALUES(target,transaction_key,available) ON CONFLICT DO NOTHING;
   END IF;
  END IF;
 END LOOP;
 DELETE FROM notifications.offer_alert_signals WHERE transaction_id=transaction_key;
 RETURN NULL;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.flush_offer_alert_signals() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION notifications.observe_offer_stock() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE stock_key uuid; target bigint;
BEGIN
 IF TG_TABLE_SCHEMA='catalog' THEN
  PERFORM notifications.record_offer_alert(NEW.id);
  RETURN NULL;
 ELSIF TG_TABLE_NAME='stock' THEN
  IF TG_OP='DELETE' THEN stock_key:=coalesce(OLD.parent_stock_id,OLD.id);
  ELSE stock_key:=coalesce(NEW.parent_stock_id,NEW.id); END IF;
 ELSE
  IF TG_OP='DELETE' THEN
   SELECT catalog_stock_id INTO stock_key FROM inventory.stock WHERE id=OLD.stock_id;
  ELSE
   SELECT catalog_stock_id INTO stock_key FROM inventory.stock WHERE id=NEW.stock_id;
  END IF;
 END IF;
 FOR target IN SELECT id FROM catalog.store_items WHERE stock_id=stock_key ORDER BY id LOOP
  PERFORM notifications.record_offer_alert(target);
 END LOOP;
 RETURN NULL;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.observe_offer_stock() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION notifications.observe_offer_branch() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE target bigint;
BEGIN
 IF NEW.enabled IS NOT DISTINCT FROM OLD.enabled AND NEW.pickup_public IS NOT DISTINCT FROM OLD.pickup_public
 THEN RETURN NULL; END IF;
 FOR target IN
  SELECT DISTINCT i.id FROM inventory.stock s JOIN catalog.store_items i ON i.stock_id=s.parent_stock_id
  WHERE s.branch_store_id=NEW.store_id AND s.branch_id=NEW.id
   AND EXISTS(SELECT FROM notifications.offer_alerts a WHERE a.item_id=i.id AND a.notified_at IS NULL)
  ORDER BY i.id
 LOOP PERFORM notifications.record_offer_alert(target); END LOOP;
 RETURN NULL;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.observe_offer_branch() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION notifications.offer_alert(subject uuid, target bigint, desired boolean, mark_read boolean) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; alert notifications.offer_alerts%ROWTYPE; item record; subscribed boolean; withdrawn boolean;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 -- Serialize this person's subscription limit and retries.
 IF desired IS NOT NULL OR mark_read THEN
  PERFORM pg_advisory_xact_lock(hashtextextended('bthwani.offer-alert-customer:'||actor::text,0));
 END IF;
 SELECT * INTO alert FROM notifications.offer_alerts WHERE customer_id=actor AND item_id=target;
 IF desired IS TRUE AND alert.item_id IS NULL THEN
  -- Match checkout's publication locks before locking the offer itself.
  PERFORM 1 FROM catalog.store_items i
   JOIN merchants.store_drafts d ON d.store_id=i.store_id AND d.stage='published'
   JOIN merchants.store_owners o ON o.store_id=d.store_id
   JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
   WHERE i.id=target FOR SHARE OF d,o,m;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  PERFORM 1 FROM catalog.store_items WHERE id=target FOR SHARE;
  -- Coordinate branch visibility edits with the first subscription.
  PERFORM b.id FROM catalog.store_items i
   JOIN inventory.stock s ON s.parent_stock_id=i.stock_id
   JOIN merchants.store_branches b ON b.store_id=s.branch_store_id AND b.id=s.branch_id
   WHERE i.id=target ORDER BY b.id FOR SHARE OF b;
  PERFORM pg_advisory_xact_lock(hashtextextended('bthwani.offer-alert-item:'||target::text,0));
  SELECT * INTO item FROM catalog.alertable_store_items WHERE id=target;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  IF (SELECT count(*) FROM notifications.offer_alerts WHERE customer_id=actor)>=100 THEN RETURN '409'::jsonb; END IF;
  IF NOT EXISTS(SELECT FROM notifications.offer_alerts WHERE item_id=target AND notified_at IS NULL) THEN
   INSERT INTO notifications.offer_alert_stock_state(item_id,sources)
    VALUES(target,notifications.offer_stock_snapshot(target))
    ON CONFLICT(item_id) DO UPDATE SET sources=excluded.sources;
  END IF;
  INSERT INTO notifications.offer_alerts(customer_id,item_id,store_id,title,measured,start_after,armed)
   VALUES(actor,target,item.store_id,item.title,item.measured,
    coalesce((SELECT max(id) FROM notifications.offer_alert_events WHERE item_id=target),0),
    NOT catalog.offer_in_stock(target))
   ON CONFLICT(customer_id,item_id) DO NOTHING;
  SELECT * INTO alert FROM notifications.offer_alerts WHERE customer_id=actor AND item_id=target;
 ELSIF desired IS FALSE AND alert.item_id IS NOT NULL THEN
  DELETE FROM notifications.offer_alerts WHERE customer_id=actor AND item_id=target;
 ELSIF mark_read THEN
  IF alert.notified_at IS NULL THEN RETURN '409'::jsonb; END IF;
  UPDATE notifications.offer_alerts SET read_at=coalesce(read_at,clock_timestamp())
   WHERE customer_id=actor AND item_id=target RETURNING * INTO alert;
 END IF;
 subscribed:=alert.item_id IS NOT NULL AND desired IS DISTINCT FROM false;
 SELECT * INTO item FROM catalog.alertable_store_items WHERE id=target;
 withdrawn:=item.id IS NULL;
 IF alert.item_id IS NULL AND withdrawn THEN RETURN '404'::jsonb; END IF;
 RETURN jsonb_build_object('itemId',target,'storeId',coalesce(item.store_id,alert.store_id),
  'title',coalesce(item.title,alert.title),'measured',coalesce(item.measured,alert.measured),'withdrawn',withdrawn,
  'subscribed',subscribed,'notified',subscribed AND alert.notified_at IS NOT NULL,
  'read',subscribed AND alert.read_at IS NOT NULL);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.offer_alert(subject uuid, target bigint, desired boolean, mark_read boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.offer_alert(subject uuid, target bigint, desired boolean, mark_read boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.offer_alert_list(subject uuid) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; result jsonb;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('itemId',a.item_id,'storeId',coalesce(i.store_id,a.store_id),
  'title',coalesce(i.title,a.title),'measured',coalesce(i.measured,a.measured),'withdrawn',i.id IS NULL,
  'subscribed',true,'notified',a.notified_at IS NOT NULL,'read',a.read_at IS NOT NULL)
  ORDER BY a.item_id DESC),'[]'::jsonb)
 INTO result FROM notifications.offer_alerts a LEFT JOIN catalog.alertable_store_items i ON i.id=a.item_id
 WHERE a.customer_id=actor;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.offer_alert_list(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.offer_alert_list(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.next_offer_alert_items(after_item bigint) RETURNS SETOF bigint
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT DISTINCT item_id FROM notifications.offer_alerts
 WHERE notified_at IS NULL AND item_id>after_item ORDER BY item_id LIMIT 50;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.next_offer_alert_items(after_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.next_offer_alert_items(after_item bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.reconcile_offer_alert(target bigint) RETURNS void
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE stock boolean;
BEGIN
 stock:=catalog.offer_in_stock(target);
 IF stock AND NOT catalog.offer_orderable(target) THEN RETURN; END IF;
 IF NOT EXISTS(SELECT FROM notifications.offer_alerts
  WHERE item_id=target AND notified_at IS NULL AND armed=stock) THEN RETURN; END IF;
 IF NOT EXISTS(SELECT FROM notifications.offer_alert_events WHERE item_id=target) THEN
  PERFORM notifications.record_offer_alert(target);
 END IF;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.reconcile_offer_alert(target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.reconcile_offer_alert(target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.next_offer_alert_events() RETURNS SETOF bigint
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT e.id FROM notifications.offer_alert_events e WHERE e.retry_at<=clock_timestamp()
  AND NOT EXISTS(SELECT FROM notifications.offer_alert_events earlier WHERE earlier.item_id=e.item_id AND earlier.id<e.id)
 ORDER BY e.id LIMIT 50;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.next_offer_alert_events() FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.next_offer_alert_events() TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.process_offer_alert_event(event_id bigint) RETURNS boolean
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE event notifications.offer_alert_events%ROWTYPE; customers bigint[]; stock boolean; eligible boolean;
BEGIN
 SELECT * INTO event FROM notifications.offer_alert_events WHERE id=event_id FOR UPDATE SKIP LOCKED;
 IF NOT FOUND OR EXISTS(SELECT FROM notifications.offer_alert_events
  WHERE item_id=event.item_id AND id<event.id) THEN RETURN false; END IF;
 SELECT array_agg(customer_id ORDER BY customer_id) INTO customers FROM (
  SELECT customer_id FROM notifications.offer_alerts
  WHERE item_id=event.item_id AND customer_id>event.cursor_customer AND start_after<event.id AND notified_at IS NULL
  ORDER BY customer_id LIMIT 100 FOR UPDATE
 ) page;
 IF customers IS NOT NULL THEN
  -- The signal records stock after acquiring the offer lock at transaction end.
  -- A current eligibility check prevents sending an obsolete availability alert.
  stock:=event.in_stock;
  IF stock THEN
   eligible:=catalog.offer_orderable(event.item_id);
   IF eligible THEN
    UPDATE notifications.offer_alerts SET notified_at=clock_timestamp(),armed=false
     WHERE item_id=event.item_id AND customer_id=ANY(customers) AND armed AND notified_at IS NULL;
   END IF;
  ELSE
   UPDATE notifications.offer_alerts SET armed=true
    WHERE item_id=event.item_id AND customer_id=ANY(customers) AND NOT armed AND notified_at IS NULL;
  END IF;
 END IF;
 IF coalesce(cardinality(customers),0)=100 THEN
  UPDATE notifications.offer_alert_events SET cursor_customer=customers[100],attempts=0,retry_at='-infinity' WHERE id=event.id;
 ELSE
  DELETE FROM notifications.offer_alert_events WHERE id=event.id;
 END IF;
 RETURN true;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.process_offer_alert_event(event_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.process_offer_alert_event(event_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.defer_offer_alert_event(event_id bigint) RETURNS void
 LANGUAGE sql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 UPDATE notifications.offer_alert_events SET attempts=least(attempts+1,20),
  retry_at=clock_timestamp()+make_interval(secs=>least(60,power(2,least(attempts,6))::integer))
 WHERE id=event_id;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.defer_offer_alert_event(event_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.defer_offer_alert_event(event_id bigint) TO scope_runtime;
