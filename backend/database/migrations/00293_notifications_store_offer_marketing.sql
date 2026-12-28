-- +goose Up
ALTER TABLE notifications.customer_notification_preferences
 ADD COLUMN store_marketing_enabled boolean NOT NULL DEFAULT true,
 ADD COLUMN store_marketing_since timestamptz DEFAULT '-infinity',
 ADD CHECK ((store_marketing_enabled AND store_marketing_since IS NOT NULL)
         OR (NOT store_marketing_enabled AND store_marketing_since IS NULL));

CREATE TABLE notifications.store_offer_follows (
 customer_id bigint NOT NULL REFERENCES identity.people(id) ON DELETE CASCADE,
 store_id bigint NOT NULL REFERENCES merchants.stores(id) ON DELETE CASCADE,
 store_name text NOT NULL,
 consented_at timestamptz NOT NULL,
 revoked_at timestamptz,
 PRIMARY KEY(customer_id,store_id),
 CHECK(revoked_at IS NULL OR revoked_at>=consented_at)
);
CREATE INDEX store_offer_follows_fanout ON notifications.store_offer_follows(store_id,customer_id)
 WHERE revoked_at IS NULL;

CREATE TABLE notifications.store_marketing_consent_events (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 customer_id bigint NOT NULL REFERENCES identity.people(id) ON DELETE CASCADE,
 store_id bigint,
 action text NOT NULL CHECK(action IN ('follow','unfollow','enable','disable')),
 occurred_at timestamptz NOT NULL,
 CHECK((action IN ('follow','unfollow'))=(store_id IS NOT NULL))
);
CREATE INDEX store_marketing_consent_history ON notifications.store_marketing_consent_events(customer_id,id);


CREATE TABLE notifications.store_offer_events (
 item_id bigint PRIMARY KEY REFERENCES catalog.offer_publications(item_id) ON DELETE CASCADE,
 cursor_customer bigint NOT NULL DEFAULT 0 CHECK(cursor_customer>=0),
 completed boolean NOT NULL DEFAULT false,
 retry_at timestamptz NOT NULL DEFAULT '-infinity',
 attempts integer NOT NULL DEFAULT 0 CHECK(attempts BETWEEN 0 AND 20)
);
CREATE INDEX store_offer_events_pending ON notifications.store_offer_events(retry_at,item_id) WHERE NOT completed;

CREATE TABLE notifications.store_offer_messages (
 customer_id bigint NOT NULL REFERENCES identity.people(id) ON DELETE CASCADE,
 item_id bigint NOT NULL,
 store_id bigint NOT NULL,
 store_name text,
 title text,
 measured boolean,
 attempts integer NOT NULL DEFAULT 0 CHECK(attempts BETWEEN 0 AND 20),
 not_before timestamptz NOT NULL,
 expires_at timestamptz NOT NULL,
 delivered_at timestamptz,
 read_at timestamptz,
 PRIMARY KEY(customer_id,item_id),
 CHECK(read_at IS NULL OR delivered_at IS NOT NULL),
 CHECK(not_before<=expires_at),
 CHECK(delivered_at IS NULL OR (delivered_at>=not_before AND store_name IS NOT NULL AND title IS NOT NULL AND measured IS NOT NULL))
);
CREATE INDEX store_offer_messages_due ON notifications.store_offer_messages(not_before,customer_id,item_id)
 WHERE delivered_at IS NULL;
CREATE INDEX store_offer_messages_inbox ON notifications.store_offer_messages(customer_id,delivered_at DESC,item_id DESC)
 WHERE delivered_at IS NOT NULL;
CREATE INDEX store_offer_messages_unread ON notifications.store_offer_messages(customer_id,item_id)
 WHERE delivered_at IS NOT NULL AND read_at IS NULL;

-- +goose StatementBegin
CREATE FUNCTION notifications.queue_store_offer() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 INSERT INTO notifications.store_offer_events(item_id) VALUES(NEW.item_id);
 RETURN NULL;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.queue_store_offer() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION notifications.store_offer_follow_state(actor bigint,target bigint) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT CASE WHEN EXISTS(SELECT FROM merchants.published_stores WHERE id=target)
   OR EXISTS(SELECT FROM notifications.store_offer_follows WHERE customer_id=actor AND store_id=target)
  THEN jsonb_build_object('storeId',target,
   'following',EXISTS(SELECT FROM notifications.store_offer_follows
    WHERE customer_id=actor AND store_id=target AND revoked_at IS NULL),
   'published',EXISTS(SELECT FROM merchants.published_stores WHERE id=target),
   'marketingEnabled',coalesce((SELECT store_marketing_enabled
    FROM notifications.customer_notification_preferences WHERE customer_id=actor),true))
  ELSE '404'::jsonb END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.store_offer_follow_state(actor bigint,target bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION notifications.store_offer_follow(subject uuid,target bigint,desired boolean) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; following boolean; published boolean; enabled boolean; changed_at timestamptz;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF desired IS NULL THEN RETURN notifications.store_offer_follow_state(actor,target); END IF;
 PERFORM 1 FROM identity.people WHERE id=actor FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM identity.identity_links WHERE provider_subject=subject AND person_id=actor FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM catalog.lock_store_offer_publication(target);
 SELECT EXISTS(SELECT FROM merchants.published_stores WHERE id=target) INTO published;
 SELECT EXISTS(SELECT FROM notifications.store_offer_follows
  WHERE customer_id=actor AND store_id=target AND revoked_at IS NULL) INTO following;
 SELECT coalesce((SELECT store_marketing_enabled FROM notifications.customer_notification_preferences
  WHERE customer_id=actor),true) INTO enabled;
 IF desired IS TRUE AND NOT following THEN
  IF NOT published THEN RETURN '404'::jsonb; END IF;
  IF NOT enabled OR (SELECT count(*) FROM notifications.store_offer_follows
   WHERE customer_id=actor AND revoked_at IS NULL)>=100 THEN RETURN '409'::jsonb; END IF;
  changed_at:=clock_timestamp();
  INSERT INTO notifications.store_offer_follows(customer_id,store_id,store_name,consented_at,revoked_at)
  SELECT actor,target,name,changed_at,NULL FROM merchants.published_stores WHERE id=target
  ON CONFLICT(customer_id,store_id) DO UPDATE SET store_name=excluded.store_name,consented_at=excluded.consented_at,revoked_at=NULL;
  IF NOT FOUND THEN RETURN '409'::jsonb; END IF;
  INSERT INTO notifications.store_marketing_consent_events(customer_id,store_id,action,occurred_at)
  VALUES(actor,target,'follow',changed_at);
  following:=true;
 ELSIF desired IS FALSE AND following THEN
  changed_at:=clock_timestamp();
  UPDATE notifications.store_offer_follows SET revoked_at=changed_at
   WHERE customer_id=actor AND store_id=target;
  INSERT INTO notifications.store_marketing_consent_events(customer_id,store_id,action,occurred_at)
  VALUES(actor,target,'unfollow',changed_at);
  following:=false;
 ELSIF NOT published AND NOT EXISTS(SELECT FROM notifications.store_offer_follows
   WHERE customer_id=actor AND store_id=target) THEN RETURN '404'::jsonb;
 END IF;
 RETURN notifications.store_offer_follow_state(actor,target);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.store_offer_follow(subject uuid,target bigint,desired boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.store_offer_follow(subject uuid,target bigint,desired boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.followed_offer_stores(subject uuid) RETURNS jsonb
 LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; result jsonb;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('storeId',f.store_id,'name',coalesce(p.name,f.store_name),
  'published',p.id IS NOT NULL) ORDER BY f.store_id DESC),'[]'::jsonb) INTO result
 FROM notifications.store_offer_follows f LEFT JOIN merchants.published_stores p ON p.id=f.store_id
 WHERE f.customer_id=actor AND f.revoked_at IS NULL;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.followed_offer_stores(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.followed_offer_stores(subject uuid) TO scope_runtime;

DROP FUNCTION notifications.set_customer_preferences(uuid,bigint,boolean);
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION notifications.customer_preferences(subject uuid) RETURNS jsonb
 LANGUAGE sql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT coalesce((SELECT jsonb_build_object('offerAlertsEnabled',coalesce(p.offer_alerts_enabled,true),
  'storeMarketingEnabled',coalesce(p.store_marketing_enabled,true),'revision',coalesce(p.revision,0)::text)
 FROM identity.identity_links l LEFT JOIN notifications.customer_notification_preferences p ON p.customer_id=l.person_id
 WHERE l.provider_subject=subject),'404'::jsonb);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.customer_preferences(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.customer_preferences(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.set_customer_preferences(subject uuid,expected bigint,offer_enabled boolean,marketing_enabled boolean) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; current_row notifications.customer_notification_preferences%ROWTYPE;
 current_revision bigint; current_offer boolean; current_marketing boolean; boundary timestamptz;
BEGIN
 IF expected IS NULL OR expected<0 OR expected>=9223372036854775807
  OR offer_enabled IS NULL OR marketing_enabled IS NULL THEN RETURN '400'::jsonb; END IF;
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM identity.people WHERE id=actor FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM identity.identity_links WHERE provider_subject=subject AND person_id=actor FOR SHARE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO current_row FROM notifications.customer_notification_preferences WHERE customer_id=actor;
 current_revision:=coalesce(current_row.revision,0);
 current_offer:=coalesce(current_row.offer_alerts_enabled,true);
 current_marketing:=coalesce(current_row.store_marketing_enabled,true);
 IF current_offer=offer_enabled AND current_marketing=marketing_enabled THEN RETURN notifications.customer_preferences(subject); END IF;
 IF current_revision<>expected THEN RETURN '409'::jsonb; END IF;
 IF current_marketing<>marketing_enabled THEN
  PERFORM pg_advisory_xact_lock(hashtextextended('bthwani.store-marketing-boundary',0));
 END IF;
 boundary:=CASE WHEN NOT marketing_enabled THEN NULL
  WHEN NOT current_marketing THEN clock_timestamp() ELSE coalesce(current_row.store_marketing_since,'-infinity') END;
 INSERT INTO notifications.customer_notification_preferences
  (customer_id,offer_alerts_enabled,store_marketing_enabled,store_marketing_since,revision)
 VALUES(actor,offer_enabled,marketing_enabled,boundary,current_revision+1)
 ON CONFLICT(customer_id) DO UPDATE SET offer_alerts_enabled=excluded.offer_alerts_enabled,
  store_marketing_enabled=excluded.store_marketing_enabled,store_marketing_since=excluded.store_marketing_since,
  revision=excluded.revision;
 IF current_marketing<>marketing_enabled THEN
  INSERT INTO notifications.store_marketing_consent_events(customer_id,action,occurred_at)
  VALUES(actor,CASE WHEN marketing_enabled THEN 'enable' ELSE 'disable' END,coalesce(boundary,clock_timestamp()));
 END IF;
 RETURN notifications.customer_preferences(subject);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.set_customer_preferences(subject uuid,expected bigint,offer_enabled boolean,marketing_enabled boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.set_customer_preferences(subject uuid,expected bigint,offer_enabled boolean,marketing_enabled boolean) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.next_store_offer_events() RETURNS SETOF bigint
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT e.item_id FROM notifications.store_offer_events e JOIN catalog.offer_publications p ON p.item_id=e.item_id
 WHERE NOT e.completed AND e.retry_at<=clock_timestamp() ORDER BY p.first_public_at,e.item_id LIMIT 50;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.next_store_offer_events() FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.next_store_offer_events() TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.fanout_store_offer(event_item bigint) RETURNS boolean
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE event notifications.store_offer_events%ROWTYPE; publication catalog.offer_publications%ROWTYPE;
 recipients bigint[];
BEGIN
 SELECT * INTO event FROM notifications.store_offer_events WHERE item_id=event_item AND NOT completed
  FOR UPDATE SKIP LOCKED;
 IF NOT FOUND THEN RETURN false; END IF;
 SELECT * INTO STRICT publication FROM catalog.offer_publications WHERE item_id=event_item;
 SELECT array_agg(customer_id ORDER BY customer_id) INTO recipients FROM (
  SELECT f.customer_id FROM notifications.store_offer_follows f
   LEFT JOIN notifications.customer_notification_preferences p ON p.customer_id=f.customer_id
  WHERE f.store_id=publication.store_id AND f.customer_id>event.cursor_customer AND f.revoked_at IS NULL
   AND f.consented_at<=publication.first_public_at AND coalesce(p.store_marketing_enabled,true)
   AND coalesce(p.store_marketing_since,'-infinity')<=publication.first_public_at
  ORDER BY f.customer_id LIMIT 100
 ) page;
 INSERT INTO notifications.store_offer_messages(customer_id,item_id,store_id,not_before,expires_at)
 SELECT id,event_item,publication.store_id,publication.first_public_at,publication.first_public_at+interval '48 hours'
 FROM unnest(coalesce(recipients,ARRAY[]::bigint[])) id ON CONFLICT(customer_id,item_id) DO NOTHING;
 IF coalesce(cardinality(recipients),0)=100 THEN
  UPDATE notifications.store_offer_events SET cursor_customer=recipients[100],attempts=0,retry_at='-infinity'
   WHERE item_id=event_item;
 ELSE
  DELETE FROM notifications.store_offer_events WHERE item_id=event_item;
 END IF;
 RETURN true;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.fanout_store_offer(event_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.fanout_store_offer(event_item bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.next_store_offer_messages() RETURNS TABLE(customer_id bigint,item_id bigint)
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT m.customer_id,m.item_id FROM notifications.store_offer_messages m
 WHERE m.delivered_at IS NULL AND m.not_before<=clock_timestamp()
 ORDER BY m.not_before,m.customer_id,m.item_id LIMIT 100;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.next_store_offer_messages() FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.next_store_offer_messages() TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.next_marketing_time(instant timestamptz,last_delivery timestamptz) RETURNS timestamptz
 LANGUAGE plpgsql STABLE SET search_path TO 'pg_catalog' AS $$
DECLARE candidate timestamptz; local_time timestamp;
BEGIN
 candidate:=greatest(instant,last_delivery+interval '24 hours');
 local_time:=candidate AT TIME ZONE 'Asia/Aden';
 IF local_time::time>='22:00'::time THEN
  RETURN (local_time::date+1+time '08:00') AT TIME ZONE 'Asia/Aden';
 ELSIF local_time::time<'08:00'::time THEN
  RETURN (local_time::date+time '08:00') AT TIME ZONE 'Asia/Aden';
 END IF;
 RETURN candidate;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.next_marketing_time(instant timestamptz,last_delivery timestamptz) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION notifications.deliver_store_offer(actor bigint,target bigint,instant timestamptz) RETURNS boolean
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE message notifications.store_offer_messages%ROWTYPE; publication catalog.offer_publications%ROWTYPE;
 last_delivery timestamptz; due timestamptz; item_title text; store_label text; is_measured boolean;
BEGIN
 -- The same person lock serializes consent, preferences and the daily limit.
 PERFORM 1 FROM identity.people WHERE id=actor FOR UPDATE;
 IF NOT FOUND THEN RETURN false; END IF;
 SELECT * INTO message FROM notifications.store_offer_messages
  WHERE customer_id=actor AND item_id=target FOR UPDATE;
 IF NOT FOUND OR message.delivered_at IS NOT NULL THEN RETURN false; END IF;
 instant:=coalesce(instant,clock_timestamp());
 SELECT * INTO publication FROM catalog.offer_publications WHERE item_id=target;
 IF NOT FOUND OR instant>=message.expires_at OR NOT EXISTS(
  SELECT FROM notifications.store_offer_follows f
   LEFT JOIN notifications.customer_notification_preferences p ON p.customer_id=f.customer_id
  WHERE f.customer_id=actor AND f.store_id=message.store_id AND f.revoked_at IS NULL
   AND f.consented_at<=publication.first_public_at AND coalesce(p.store_marketing_enabled,true)
   AND coalesce(p.store_marketing_since,'-infinity')<=publication.first_public_at)
  OR NOT EXISTS(SELECT FROM catalog.alertable_store_items WHERE id=target AND store_id=message.store_id)
 THEN
  DELETE FROM notifications.store_offer_messages WHERE customer_id=actor AND item_id=target;
  RETURN true;
 END IF;
 SELECT max(delivered_at) INTO last_delivery FROM notifications.store_offer_messages
  WHERE customer_id=actor AND delivered_at IS NOT NULL;
 due:=notifications.next_marketing_time(instant,last_delivery);
 IF due>instant THEN
  UPDATE notifications.store_offer_messages SET not_before=least(due,expires_at)
   WHERE customer_id=actor AND item_id=target;
  RETURN true;
 END IF;
 IF NOT catalog.lock_orderable_offer(target) THEN
  UPDATE notifications.store_offer_messages SET not_before=least(instant+interval '1 second',expires_at)
   WHERE customer_id=actor AND item_id=target;
  RETURN true;
 END IF;
 IF NOT catalog.offer_orderable(target) THEN
  UPDATE notifications.store_offer_messages SET not_before=least(instant+interval '15 minutes',expires_at)
   WHERE customer_id=actor AND item_id=target;
  RETURN true;
 END IF;
 SELECT i.title,s.name,i.measured INTO item_title,store_label,is_measured FROM catalog.alertable_store_items i
  JOIN merchants.published_stores s ON s.id=i.store_id WHERE i.id=target AND i.store_id=message.store_id;
 IF NOT FOUND THEN
  DELETE FROM notifications.store_offer_messages WHERE customer_id=actor AND item_id=target;
  RETURN true;
 END IF;
 UPDATE notifications.store_offer_messages SET not_before=instant,delivered_at=instant,
  title=item_title,store_name=store_label,measured=is_measured,attempts=0
  WHERE customer_id=actor AND item_id=target;
 RETURN true;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.deliver_store_offer(actor bigint,target bigint,instant timestamptz) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION notifications.process_store_offer_message(actor bigint,target bigint) RETURNS boolean
 LANGUAGE sql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT notifications.deliver_store_offer(actor,target,NULL);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.process_store_offer_message(actor bigint,target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.process_store_offer_message(actor bigint,target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.defer_store_offer_event(target bigint) RETURNS void
 LANGUAGE sql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 UPDATE notifications.store_offer_events SET attempts=least(attempts+1,20),
  retry_at=clock_timestamp()+make_interval(secs=>least(60,power(2,least(attempts,6))::integer))
 WHERE item_id=target AND NOT completed;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.defer_store_offer_event(target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.defer_store_offer_event(target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.defer_store_offer_message(actor bigint,target bigint) RETURNS void
 LANGUAGE sql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 UPDATE notifications.store_offer_messages SET attempts=least(attempts+1,20),
  not_before=least(expires_at,clock_timestamp()+make_interval(secs=>least(60,power(2,least(attempts,6))::integer)))
 WHERE customer_id=actor AND item_id=target AND delivered_at IS NULL;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.defer_store_offer_message(actor bigint,target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.defer_store_offer_message(actor bigint,target bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.store_offer_message_json(message notifications.store_offer_messages) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('itemId',message.item_id,'storeId',message.store_id,'storeName',message.store_name,
  'title',message.title,'measured',coalesce((SELECT i.measured FROM catalog.alertable_store_items i WHERE i.id=message.item_id),message.measured),'withdrawn',NOT EXISTS(SELECT FROM catalog.alertable_store_items i WHERE i.id=message.item_id AND i.store_id=message.store_id AND catalog.offer_publicly_visible(i.id)),'read',message.read_at IS NOT NULL,
  'deliveredAt',message.delivered_at);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.store_offer_message_json(message notifications.store_offer_messages) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION notifications.store_offer_inbox(subject uuid,before_item bigint) RETURNS jsonb
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT coalesce((SELECT CASE
  WHEN before_item IS NOT NULL AND NOT EXISTS(SELECT FROM notifications.store_offer_messages anchor
    WHERE anchor.customer_id=l.person_id AND anchor.item_id=before_item AND anchor.delivered_at IS NOT NULL)
   THEN '400'::jsonb
  ELSE jsonb_build_object(
  'items',coalesce((SELECT jsonb_agg(notifications.store_offer_message_json(page.message)
    ORDER BY (page.message).delivered_at DESC,(page.message).item_id DESC)
   FROM (SELECT m AS message FROM notifications.store_offer_messages m
    WHERE m.customer_id=l.person_id AND m.delivered_at IS NOT NULL
     AND (before_item IS NULL OR (m.delivered_at,m.item_id)<(
       SELECT anchor.delivered_at,anchor.item_id FROM notifications.store_offer_messages anchor
       WHERE anchor.customer_id=l.person_id AND anchor.item_id=before_item))
    ORDER BY m.delivered_at DESC,m.item_id DESC LIMIT 50) page),'[]'::jsonb),
  'more',(SELECT count(*)>50 FROM (SELECT 1 FROM notifications.store_offer_messages m
    WHERE m.customer_id=l.person_id AND m.delivered_at IS NOT NULL
     AND (before_item IS NULL OR (m.delivered_at,m.item_id)<(
       SELECT anchor.delivered_at,anchor.item_id FROM notifications.store_offer_messages anchor
       WHERE anchor.customer_id=l.person_id AND anchor.item_id=before_item)) LIMIT 51) extra),
  'unreadCount',(SELECT count(*) FROM notifications.store_offer_messages m
    WHERE m.customer_id=l.person_id AND m.delivered_at IS NOT NULL AND m.read_at IS NULL)) END
 FROM identity.identity_links l WHERE l.provider_subject=subject),'404'::jsonb);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.store_offer_inbox(subject uuid,before_item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.store_offer_inbox(subject uuid,before_item bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.read_store_offer_message(subject uuid,target bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; message notifications.store_offer_messages%ROWTYPE;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 UPDATE notifications.store_offer_messages SET read_at=coalesce(read_at,clock_timestamp())
  WHERE customer_id=actor AND item_id=target AND delivered_at IS NOT NULL RETURNING * INTO message;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 RETURN notifications.store_offer_message_json(message);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.read_store_offer_message(subject uuid,target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.read_store_offer_message(subject uuid,target bigint) TO scope_runtime;
