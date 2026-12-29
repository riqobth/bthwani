-- +goose Up
-- A one-shot in-app reminder. This is a consent record and receipt, not a cart.
CREATE TABLE notifications.basket_reminders (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY CHECK(id<=9007199254740991),
 customer_id bigint NOT NULL REFERENCES identity.people(id),
 request_id uuid NOT NULL CHECK(request_id<>'00000000-0000-0000-0000-000000000000'::uuid),
 items jsonb NOT NULL CHECK(jsonb_typeof(items)='array'),
 created_at timestamptz NOT NULL,
 due_at timestamptz NOT NULL CHECK(due_at>created_at),
 state text NOT NULL DEFAULT 'pending' CHECK(state IN ('pending','delivered','cancelled','unavailable')),
 ended_at timestamptz,
 delivered_at timestamptz,
 read_at timestamptz,
 UNIQUE(customer_id,request_id),
 CHECK((state='pending' AND ended_at IS NULL AND delivered_at IS NULL AND read_at IS NULL)
    OR (state='delivered' AND ended_at IS NOT NULL AND delivered_at IS NOT NULL)
    OR (state IN ('cancelled','unavailable') AND ended_at IS NOT NULL AND delivered_at IS NULL AND read_at IS NULL)),
 CHECK(read_at IS NULL OR (delivered_at IS NOT NULL AND read_at>=delivered_at))
);
CREATE UNIQUE INDEX basket_reminder_one_pending ON notifications.basket_reminders(customer_id) WHERE state='pending';
CREATE INDEX basket_reminder_history ON notifications.basket_reminders(customer_id,id DESC) WHERE state='delivered';

-- +goose StatementBegin
CREATE FUNCTION notifications.canonical_basket_reminder_items(value jsonb) RETURNS jsonb
 LANGUAGE plpgsql IMMUTABLE SET search_path TO 'pg_catalog' AS $$
DECLARE line jsonb; store_id bigint; item_id bigint; qty integer; result jsonb:='[]'::jsonb;
 seen jsonb:='{}'::jsonb; stores jsonb:='{}'::jsonb; counts jsonb:='{}'::jsonb;
 key text; store_key text;
BEGIN
 IF jsonb_typeof(value) IS DISTINCT FROM 'array' OR octet_length(value::text)>50000 THEN RETURN NULL; END IF;
 IF jsonb_array_length(value) NOT BETWEEN 1 AND 400 THEN RETURN NULL; END IF;
 FOR line IN SELECT * FROM jsonb_array_elements(value) LOOP
  IF jsonb_typeof(line) IS DISTINCT FROM 'object' THEN RETURN NULL; END IF;
  IF NOT line ?& ARRAY['storeId','itemId','quantity'] OR line-ARRAY['storeId','itemId','quantity']<>'{}'::jsonb
   OR jsonb_typeof(line->'storeId') IS DISTINCT FROM 'number'
   OR jsonb_typeof(line->'itemId') IS DISTINCT FROM 'number'
   OR jsonb_typeof(line->'quantity') IS DISTINCT FROM 'number'
   OR (line->>'storeId') !~ '^[1-9][0-9]{0,15}$'
   OR (line->>'itemId') !~ '^[1-9][0-9]{0,15}$'
   OR (line->>'quantity') !~ '^[1-9][0-9]{0,4}$' THEN RETURN NULL; END IF;
  store_id:=(line->>'storeId')::bigint; item_id:=(line->>'itemId')::bigint; qty:=(line->>'quantity')::integer;
  IF store_id>9007199254740991 OR item_id>9007199254740991 OR qty>10000 THEN RETURN NULL; END IF;
  store_key:=store_id::text; key:=store_key||'.'||item_id::text;
  IF seen ? key THEN RETURN NULL; END IF;
  seen:=seen||jsonb_build_object(key,true); stores:=stores||jsonb_build_object(store_key,true);
  counts:=counts||jsonb_build_object(store_key,coalesce((counts->>store_key)::integer,0)+1);
  IF (counts->>store_key)::integer>50 THEN RETURN NULL; END IF;
 END LOOP;
 IF (SELECT count(*) FROM jsonb_object_keys(stores))>10 THEN RETURN NULL; END IF;
 SELECT jsonb_agg(jsonb_build_object('storeId',(x->>'storeId')::bigint,'itemId',(x->>'itemId')::bigint,
   'quantity',(x->>'quantity')::integer) ORDER BY (x->>'storeId')::bigint,(x->>'itemId')::bigint)
  INTO result FROM jsonb_array_elements(value) x;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.canonical_basket_reminder_items(value jsonb) FROM PUBLIC;

-- Read current published fixed-sale offers. This is a nonbinding review, with
-- no stock lock or reservation. Checkout remains responsible for commitment.
-- +goose StatementBegin
CREATE FUNCTION notifications.basket_reminder_available_count(items jsonb) RETURNS integer
 LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
 SELECT count(*)::integer FROM jsonb_array_elements(items) line
 JOIN catalog.public_store_items p ON p.id=(line->>'itemId')::bigint AND p.store_id=(line->>'storeId')::bigint
 JOIN catalog.store_items i ON i.id=p.id
 WHERE p.price_minor>=0 AND p.currency IS NOT NULL AND p.stock_qty>=(line->>'quantity')::integer
  AND catalog.offer_orderable(p.id)
  AND (i.purchase_limit IS NULL OR i.purchase_limit>=(line->>'quantity')::integer);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.basket_reminder_available_count(items jsonb) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION notifications.basket_reminder_json(r notifications.basket_reminders) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('id',r.id,'requestId',r.request_id,'items',r.items,'state',r.state,
  'createdAt',r.created_at,'dueAt',r.due_at,'deliveredAt',r.delivered_at,'read',r.read_at IS NOT NULL);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.basket_reminder_json(r notifications.basket_reminders) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION notifications.set_basket_reminder(subject uuid,request_key uuid,consent boolean,items jsonb) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; canonical jsonb; r notifications.basket_reminders%ROWTYPE; instant timestamptz;
BEGIN
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR consent IS DISTINCT FROM true THEN
  RETURN '400'::jsonb; END IF;
 canonical:=notifications.canonical_basket_reminder_items(items);
 IF canonical IS NULL THEN RETURN '400'::jsonb; END IF;
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM identity.people WHERE id=actor FOR UPDATE;
 SELECT * INTO r FROM notifications.basket_reminders WHERE customer_id=actor AND request_id=request_key FOR UPDATE;
 IF FOUND THEN
  IF r.items<>canonical THEN RETURN '409'::jsonb; END IF;
  RETURN notifications.basket_reminder_json(r);
 END IF;
 IF EXISTS(SELECT FROM notifications.basket_reminders WHERE customer_id=actor AND state='pending') THEN RETURN '409'::jsonb; END IF;
 IF notifications.basket_reminder_available_count(canonical)<>jsonb_array_length(canonical) THEN RETURN '409'::jsonb; END IF;
 instant:=clock_timestamp();
 INSERT INTO notifications.basket_reminders(customer_id,request_id,items,created_at,due_at)
  VALUES(actor,request_key,canonical,instant,instant+interval '24 hours') RETURNING * INTO r;
 RETURN notifications.basket_reminder_json(r);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.set_basket_reminder(subject uuid,request_key uuid,consent boolean,items jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.set_basket_reminder(subject uuid,request_key uuid,consent boolean,items jsonb) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.pending_basket_reminder(subject uuid) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; r notifications.basket_reminders%ROWTYPE;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT * INTO r FROM notifications.basket_reminders WHERE customer_id=actor AND state='pending';
 IF NOT FOUND THEN RETURN 'null'::jsonb; END IF;
 RETURN notifications.basket_reminder_json(r);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.pending_basket_reminder(subject uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.pending_basket_reminder(subject uuid) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.cancel_basket_reminder(subject uuid,target bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; r notifications.basket_reminders%ROWTYPE;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM identity.people WHERE id=actor FOR UPDATE;
 SELECT * INTO r FROM notifications.basket_reminders WHERE id=target AND customer_id=actor FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF r.state='pending' THEN
  UPDATE notifications.basket_reminders SET state='cancelled',ended_at=clock_timestamp() WHERE id=r.id RETURNING * INTO r;
 END IF;
 RETURN notifications.basket_reminder_json(r);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.cancel_basket_reminder(subject uuid,target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.cancel_basket_reminder(subject uuid,target bigint) TO scope_runtime;

-- A device only reconciles its verified local basket. Mismatches never cancel
-- consent automatically, since a different device may have a different cart.
-- +goose StatementBegin
CREATE FUNCTION notifications.reconcile_basket_reminder(subject uuid,target bigint,items jsonb) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; canonical jsonb; r notifications.basket_reminders%ROWTYPE; instant timestamptz; available integer;
BEGIN
 canonical:=notifications.canonical_basket_reminder_items(items);
 IF canonical IS NULL THEN RETURN '400'::jsonb; END IF;
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 PERFORM 1 FROM identity.people WHERE id=actor FOR UPDATE;
 SELECT * INTO r FROM notifications.basket_reminders WHERE id=target AND customer_id=actor FOR UPDATE;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 IF r.items<>canonical THEN RETURN '409'::jsonb; END IF;
 IF r.state<>'pending' THEN RETURN notifications.basket_reminder_json(r); END IF;
 instant:=clock_timestamp();
 IF instant<r.due_at THEN RETURN notifications.basket_reminder_json(r); END IF;
 available:=notifications.basket_reminder_available_count(canonical);
 IF available=0 THEN
  UPDATE notifications.basket_reminders SET state='unavailable',ended_at=instant WHERE id=r.id RETURNING * INTO r;
 ELSE
  UPDATE notifications.basket_reminders SET state='delivered',ended_at=instant,delivered_at=instant WHERE id=r.id RETURNING * INTO r;
 END IF;
 RETURN notifications.basket_reminder_json(r);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.reconcile_basket_reminder(subject uuid,target bigint,items jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.reconcile_basket_reminder(subject uuid,target bigint,items jsonb) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.basket_reminder_history(subject uuid,before_id bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; result jsonb;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 WITH page AS MATERIALIZED (
  SELECT * FROM notifications.basket_reminders WHERE customer_id=actor AND state='delivered'
   AND (before_id IS NULL OR id<before_id) ORDER BY id DESC LIMIT 21
 )
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(notifications.basket_reminder_json(p::notifications.basket_reminders) ORDER BY p.id DESC)
  FROM (SELECT * FROM page ORDER BY id DESC LIMIT 20) p),'[]'::jsonb),'more',(SELECT count(*)>20 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.basket_reminder_history(subject uuid,before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.basket_reminder_history(subject uuid,before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION notifications.read_basket_reminder(subject uuid,target bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; r notifications.basket_reminders%ROWTYPE;
BEGIN
 SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 UPDATE notifications.basket_reminders SET read_at=coalesce(read_at,clock_timestamp())
  WHERE id=target AND customer_id=actor AND state='delivered' RETURNING * INTO r;
 IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 RETURN notifications.basket_reminder_json(r);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.read_basket_reminder(subject uuid,target bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.read_basket_reminder(subject uuid,target bigint) TO scope_runtime;
