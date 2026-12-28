-- +goose Up
CREATE TABLE notifications.offer_price_epochs (
 item_id bigint PRIMARY KEY REFERENCES catalog.store_items(id) ON DELETE CASCADE,
 epoch bigint NOT NULL CHECK(epoch>0)
);
CREATE TABLE notifications.customer_notification_preferences (
 customer_id bigint PRIMARY KEY REFERENCES identity.people(id) ON DELETE CASCADE,
 offer_alerts_enabled boolean NOT NULL,
 revision bigint NOT NULL CHECK(revision>0)
);
ALTER TABLE notifications.offer_alerts
 DROP CONSTRAINT offer_alerts_pkey,
 ADD COLUMN kind text NOT NULL DEFAULT 'availability',
 ADD COLUMN reference_price_minor bigint,
 ADD COLUMN reference_currency text,
 ADD COLUMN reference_unit text,
 ADD COLUMN reference_measure_kind text,
 ADD COLUMN reference_epoch bigint,
 ADD COLUMN notified_price_minor bigint,
 ADD PRIMARY KEY(customer_id,item_id,kind),
 ADD CHECK(kind IN ('availability','price')),
 ADD CHECK((kind='availability' AND reference_price_minor IS NULL AND reference_currency IS NULL
   AND reference_unit IS NULL AND reference_measure_kind IS NULL AND reference_epoch IS NULL AND notified_price_minor IS NULL)
  OR (kind='price' AND reference_price_minor IS NOT NULL AND reference_currency IS NOT NULL
   AND reference_unit IS NOT NULL AND reference_epoch IS NOT NULL AND reference_price_minor BETWEEN 1 AND 9007199254740991
   AND reference_currency ~ '^[A-Z]{3}$' AND char_length(reference_unit) BETWEEN 1 AND 40
   AND (reference_measure_kind IS NULL OR reference_measure_kind IN ('mass','volume','length'))
   AND reference_epoch>=0 AND (measured=(reference_measure_kind IS NOT NULL))
   AND ((notified_at IS NULL AND notified_price_minor IS NULL)
    OR (notified_at IS NOT NULL AND notified_price_minor IS NOT NULL AND notified_price_minor>=0 AND notified_price_minor<reference_price_minor))));
CREATE INDEX offer_alerts_price_pending ON notifications.offer_alerts
 (item_id,reference_currency,reference_unit,reference_measure_kind,reference_epoch,reference_price_minor,customer_id)
 WHERE kind='price' AND notified_at IS NULL;

-- +goose StatementBegin
CREATE FUNCTION notifications.advance_offer_price_epoch(target bigint) RETURNS void
 LANGUAGE sql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 INSERT INTO notifications.offer_price_epochs(item_id,epoch) VALUES(target,1)
 ON CONFLICT(item_id) DO UPDATE SET epoch=notifications.offer_price_epochs.epoch+1;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.advance_offer_price_epoch(target bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION notifications.observe_offer_price_terms() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE target bigint;
BEGIN
 IF TG_TABLE_SCHEMA='catalog' THEN
  IF (NEW.currency,NEW.unit,NEW.stock_id) IS DISTINCT FROM (OLD.currency,OLD.unit,OLD.stock_id) THEN
   PERFORM notifications.advance_offer_price_epoch(NEW.id);
  END IF;
 ELSE
  -- A variable unit can be introduced after its offer is created.
  FOR target IN SELECT i.id FROM catalog.store_items i WHERE i.stock_id=NEW.stock_id ORDER BY i.id FOR UPDATE LOOP
   PERFORM notifications.advance_offer_price_epoch(target);
   PERFORM notifications.record_offer_alert(target);
  END LOOP;
 END IF;
 RETURN NULL;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.observe_offer_price_terms() FROM PUBLIC;

-- A price is eligible for comparison only in the original terms epoch.
CREATE VIEW notifications.pending_offer_price_alerts AS
 SELECT a.customer_id,a.item_id,i.price_minor,a.start_after
 FROM notifications.offer_alerts a JOIN catalog.alertable_store_items i ON i.id=a.item_id
 LEFT JOIN notifications.offer_price_epochs e ON e.item_id=a.item_id
 LEFT JOIN notifications.customer_notification_preferences p ON p.customer_id=a.customer_id
 WHERE a.kind='price' AND a.notified_at IS NULL AND coalesce(p.offer_alerts_enabled,true)
  AND a.reference_epoch=coalesce(e.epoch,0) AND a.reference_currency=i.currency
  AND a.reference_unit=i.unit AND a.reference_measure_kind IS NOT DISTINCT FROM i.measure_kind
  AND i.price_minor<a.reference_price_minor;

-- +goose StatementBegin
CREATE FUNCTION notifications.offer_alert_for_kind(subject uuid,target bigint,alert_kind text,desired boolean,mark_read boolean) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; alert notifications.offer_alerts%ROWTYPE; item catalog.alertable_store_items%ROWTYPE; subscribed boolean; epoch bigint;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject;
 IF actor IS NULL OR alert_kind NOT IN ('availability','price') THEN RETURN '404'::jsonb; END IF;
 -- Account deletion locks the person before cascading to identity links and alerts.
 PERFORM 1 FROM identity.people WHERE id=actor FOR KEY SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM identity.identity_links WHERE provider_subject=subject AND person_id=actor FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF desired IS NOT NULL OR mark_read THEN
  PERFORM pg_advisory_xact_lock(hashtextextended('bthwani.offer-alert-customer:'||actor::text,0));
 END IF;
 SELECT * INTO alert FROM notifications.offer_alerts WHERE customer_id=actor AND item_id=target AND kind=alert_kind;
 IF desired IS TRUE AND alert.item_id IS NULL THEN
  PERFORM 1 FROM catalog.store_items i
   JOIN merchants.store_drafts d ON d.store_id=i.store_id AND d.stage='published'
   JOIN merchants.store_owners o ON o.store_id=d.store_id
   JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
   WHERE i.id=target FOR SHARE OF d,o,m;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  PERFORM 1 FROM catalog.store_items WHERE id=target FOR SHARE;
  PERFORM b.id FROM catalog.store_items i
   JOIN inventory.stock s ON s.parent_stock_id=i.stock_id
   JOIN merchants.store_branches b ON b.store_id=s.branch_store_id AND b.id=s.branch_id
   WHERE i.id=target ORDER BY b.id FOR SHARE OF b;
  PERFORM pg_advisory_xact_lock(hashtextextended('bthwani.offer-alert-item:'||target::text,0));
  SELECT * INTO item FROM catalog.alertable_store_items WHERE id=target;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
  IF (alert_kind='price' AND item.price_minor=0)
   OR (SELECT count(*) FROM notifications.offer_alerts WHERE customer_id=actor)>=100 THEN RETURN '409'::jsonb; END IF;
  IF NOT EXISTS(SELECT FROM notifications.offer_alerts WHERE item_id=target AND notified_at IS NULL) THEN
   INSERT INTO notifications.offer_alert_stock_state(item_id,sources)
    VALUES(target,notifications.offer_stock_snapshot(target))
    ON CONFLICT(item_id) DO UPDATE SET sources=excluded.sources;
  END IF;
  SELECT coalesce((SELECT e.epoch FROM notifications.offer_price_epochs e WHERE e.item_id=target),0) INTO epoch;
  INSERT INTO notifications.offer_alerts(customer_id,item_id,store_id,title,measured,start_after,armed,kind,
   reference_price_minor,reference_currency,reference_unit,reference_measure_kind,reference_epoch)
  VALUES(actor,target,item.store_id,item.title,item.measured,
   coalesce((SELECT max(id) FROM notifications.offer_alert_events WHERE item_id=target),0),
   alert_kind='availability' AND NOT catalog.offer_in_stock(target),alert_kind,
   CASE WHEN alert_kind='price' THEN item.price_minor END,CASE WHEN alert_kind='price' THEN item.currency END,
   CASE WHEN alert_kind='price' THEN item.unit END,CASE WHEN alert_kind='price' THEN item.measure_kind END,
   CASE WHEN alert_kind='price' THEN epoch END)
  ON CONFLICT(customer_id,item_id,kind) DO NOTHING;
  SELECT * INTO alert FROM notifications.offer_alerts WHERE customer_id=actor AND item_id=target AND kind=alert_kind;
 ELSIF desired IS FALSE AND alert.item_id IS NOT NULL THEN
  DELETE FROM notifications.offer_alerts WHERE customer_id=actor AND item_id=target AND kind=alert_kind;
 ELSIF mark_read THEN
  IF alert.notified_at IS NULL THEN RETURN '409'::jsonb; END IF;
  UPDATE notifications.offer_alerts SET read_at=coalesce(read_at,clock_timestamp())
   WHERE customer_id=actor AND item_id=target AND kind=alert_kind RETURNING * INTO alert;
 END IF;
 subscribed:=alert.item_id IS NOT NULL AND desired IS DISTINCT FROM false;
 SELECT * INTO item FROM catalog.alertable_store_items WHERE id=target;
 IF item.id IS NULL AND alert.item_id IS NULL THEN RETURN '404'::jsonb; END IF;
 RETURN notifications.offer_alert_json(target,alert_kind,alert,item,subscribed);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.offer_alert_for_kind(subject uuid,target bigint,alert_kind text,desired boolean,mark_read boolean) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION notifications.offer_alert_json(target bigint,alert_kind text,a notifications.offer_alerts,i catalog.alertable_store_items,subscribed boolean) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('itemId',target,'storeId',coalesce(i.store_id,a.store_id),
  'title',coalesce(i.title,a.title),'measured',coalesce(i.measured,a.measured),'withdrawn',i.id IS NULL,
  'subscribed',subscribed,'notified',subscribed AND a.notified_at IS NOT NULL,'read',subscribed AND a.read_at IS NOT NULL)
 || CASE WHEN alert_kind='price' THEN jsonb_build_object(
  'referencePriceMinor',CASE WHEN subscribed THEN a.reference_price_minor ELSE coalesce(i.price_minor,a.reference_price_minor) END,
  'referenceCurrency',CASE WHEN subscribed THEN a.reference_currency ELSE coalesce(i.currency,a.reference_currency) END,
  'referenceUnit',CASE WHEN subscribed THEN a.reference_unit ELSE coalesce(i.unit,a.reference_unit) END,
  'notifiedPriceMinor',CASE WHEN subscribed THEN a.notified_price_minor END,
  'comparisonValid',i.id IS NOT NULL AND (NOT subscribed OR
    (a.reference_epoch=coalesce((SELECT e.epoch FROM notifications.offer_price_epochs e WHERE e.item_id=target),0)
     AND a.reference_currency=i.currency AND a.reference_unit=i.unit
     AND a.reference_measure_kind IS NOT DISTINCT FROM i.measure_kind)))
 ELSE '{}'::jsonb END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.offer_alert_json(target bigint,alert_kind text,a notifications.offer_alerts,i catalog.alertable_store_items,subscribed boolean) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION notifications.offer_alert_list_for_kind(subject uuid,alert_kind text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; result jsonb;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL OR alert_kind NOT IN ('availability','price') THEN RETURN '404'::jsonb; END IF;
 SELECT coalesce(jsonb_agg(notifications.offer_alert_json(a.item_id,alert_kind,a,i,true) ORDER BY a.item_id DESC),'[]'::jsonb)
 INTO result FROM notifications.offer_alerts a LEFT JOIN catalog.alertable_store_items i ON i.id=a.item_id
 WHERE a.customer_id=actor AND a.kind=alert_kind;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.offer_alert_list_for_kind(subject uuid,alert_kind text) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION notifications.offer_alert(subject uuid,target bigint,desired boolean,mark_read boolean) RETURNS jsonb
 LANGUAGE sql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT notifications.offer_alert_for_kind(subject,target,'availability',desired,mark_read);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.offer_alert(subject uuid,target bigint,desired boolean,mark_read boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.offer_alert(subject uuid,target bigint,desired boolean,mark_read boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.offer_price_alert(subject uuid,target bigint,desired boolean,mark_read boolean) RETURNS jsonb
 LANGUAGE sql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT notifications.offer_alert_for_kind(subject,target,'price',desired,mark_read);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.offer_price_alert(subject uuid,target bigint,desired boolean,mark_read boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.offer_price_alert(subject uuid,target bigint,desired boolean,mark_read boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION notifications.offer_alert_list(subject uuid) RETURNS jsonb
 LANGUAGE sql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT notifications.offer_alert_list_for_kind(subject,'availability');
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.offer_alert_list(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.offer_alert_list(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.offer_price_alert_list(subject uuid) RETURNS jsonb
 LANGUAGE sql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT notifications.offer_alert_list_for_kind(subject,'price');
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.offer_price_alert_list(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.offer_price_alert_list(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.customer_preferences(subject uuid) RETURNS jsonb
 LANGUAGE sql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT coalesce((SELECT jsonb_build_object('offerAlertsEnabled',coalesce(p.offer_alerts_enabled,true),
  'revision',coalesce(p.revision,0)::text)
 FROM identity.identity_links l LEFT JOIN notifications.customer_notification_preferences p ON p.customer_id=l.person_id
 WHERE l.provider_subject=subject),'404'::jsonb);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.customer_preferences(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.customer_preferences(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.set_customer_preferences(subject uuid,expected bigint,enabled boolean) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; current_revision bigint; current_enabled boolean;
BEGIN
 IF expected IS NULL OR expected<0 OR expected>=9223372036854775807 OR enabled IS NULL THEN RETURN '400'::jsonb; END IF;
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 -- Delivery takes KEY SHARE on the same person before locking subscriptions.
 PERFORM 1 FROM identity.people WHERE id=actor FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM identity.identity_links WHERE provider_subject=subject AND person_id=actor FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT p.revision,p.offer_alerts_enabled INTO current_revision,current_enabled
  FROM notifications.customer_notification_preferences p WHERE p.customer_id=actor;
 current_revision:=coalesce(current_revision,0); current_enabled:=coalesce(current_enabled,true);
 IF current_enabled=enabled THEN RETURN notifications.customer_preferences(subject); END IF;
 IF current_revision<>expected THEN RETURN '409'::jsonb; END IF;
 INSERT INTO notifications.customer_notification_preferences(customer_id,offer_alerts_enabled,revision)
 VALUES(actor,enabled,current_revision+1)
 ON CONFLICT(customer_id) DO UPDATE SET offer_alerts_enabled=excluded.offer_alerts_enabled,revision=excluded.revision;
 RETURN notifications.customer_preferences(subject);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.set_customer_preferences(subject uuid,expected bigint,enabled boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.set_customer_preferences(subject uuid,expected bigint,enabled boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION notifications.flush_offer_alert_signals() RETURNS trigger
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
   IF ((available OR lost) AND EXISTS(SELECT FROM notifications.offer_alerts
      WHERE item_id=target AND kind='availability' AND notified_at IS NULL))
    OR (NOT EXISTS(SELECT FROM notifications.offer_alert_events WHERE item_id=target)
      AND EXISTS(SELECT FROM notifications.pending_offer_price_alerts WHERE item_id=target)) THEN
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
CREATE OR REPLACE FUNCTION notifications.reconcile_offer_alert(target bigint) RETURNS void
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE stock boolean; availability_needed boolean; price_needed boolean;
BEGIN
 IF EXISTS(SELECT FROM notifications.offer_alert_events WHERE item_id=target) THEN RETURN; END IF;
 stock:=catalog.offer_in_stock(target);
 SELECT EXISTS(SELECT FROM notifications.offer_alerts a
  LEFT JOIN notifications.customer_notification_preferences p ON p.customer_id=a.customer_id
  WHERE a.item_id=target AND a.kind='availability' AND a.notified_at IS NULL AND a.armed=stock
   AND (NOT stock OR coalesce(p.offer_alerts_enabled,true))) INTO availability_needed;
 SELECT EXISTS(SELECT FROM notifications.pending_offer_price_alerts WHERE item_id=target) INTO price_needed;
 IF NOT availability_needed AND NOT price_needed THEN RETURN; END IF;
 IF stock AND NOT catalog.offer_orderable(target) THEN RETURN; END IF;
 PERFORM notifications.record_offer_alert(target);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.reconcile_offer_alert(target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.reconcile_offer_alert(target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION notifications.process_offer_alert_event(event_id bigint) RETURNS boolean
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE event notifications.offer_alert_events%ROWTYPE; locked_event notifications.offer_alert_events%ROWTYPE;
 target bigint; customers bigint[]; eligible boolean;
BEGIN
 SELECT * INTO event FROM notifications.offer_alert_events WHERE id=event_id;
 IF NOT FOUND THEN RETURN false; END IF;
 target:=event.item_id;
 SELECT array_agg(customer_id ORDER BY customer_id) INTO customers FROM (
  SELECT customer_id FROM (
   (SELECT customer_id FROM notifications.offer_alerts
    WHERE item_id=target AND kind='availability' AND customer_id>event.cursor_customer
     AND start_after<event.id AND notified_at IS NULL ORDER BY customer_id LIMIT 100)
   UNION
   (SELECT p.customer_id FROM notifications.pending_offer_price_alerts p
    WHERE event.in_stock AND p.item_id=target AND p.customer_id>event.cursor_customer AND p.start_after<event.id
    ORDER BY p.customer_id LIMIT 100)
  ) candidates ORDER BY customer_id LIMIT 100
 ) page;
 -- Checkout locks people before stock and offers. Follow that order before
 -- taking the offer, event and subscription locks, then recheck the cursor.
 PERFORM p.id FROM identity.people p WHERE p.id=ANY(customers) ORDER BY p.id FOR KEY SHARE;
 PERFORM 1 FROM catalog.store_items WHERE id=target FOR SHARE;
 SELECT * INTO locked_event FROM notifications.offer_alert_events WHERE id=event_id FOR UPDATE SKIP LOCKED;
 IF NOT FOUND OR locked_event.cursor_customer<>event.cursor_customer
  OR EXISTS(SELECT FROM notifications.offer_alert_events WHERE item_id=target AND id<event.id)
 THEN RETURN false; END IF;
 IF customers IS NOT NULL THEN
  PERFORM a.customer_id FROM notifications.offer_alerts a
   WHERE a.item_id=target AND a.customer_id=ANY(customers) ORDER BY a.customer_id,a.kind FOR UPDATE;
  IF event.in_stock THEN
   eligible:=catalog.offer_orderable(target);
   IF eligible THEN
    UPDATE notifications.offer_alerts a SET notified_at=clock_timestamp(),armed=false
    WHERE a.item_id=target AND a.customer_id=ANY(customers) AND a.kind='availability'
     AND a.start_after<event.id AND a.armed AND a.notified_at IS NULL
     AND NOT EXISTS(SELECT FROM notifications.customer_notification_preferences p
      WHERE p.customer_id=a.customer_id AND NOT p.offer_alerts_enabled);
    UPDATE notifications.offer_alerts a SET notified_at=clock_timestamp(),notified_price_minor=p.price_minor
    FROM notifications.pending_offer_price_alerts p
    WHERE a.item_id=target AND a.customer_id=ANY(customers) AND a.kind='price' AND a.start_after<event.id
     AND p.item_id=a.item_id AND p.customer_id=a.customer_id;
   END IF;
  ELSE
   UPDATE notifications.offer_alerts a SET armed=true
   WHERE a.item_id=target AND a.customer_id=ANY(customers) AND a.kind='availability'
    AND a.start_after<event.id AND NOT a.armed AND a.notified_at IS NULL;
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
