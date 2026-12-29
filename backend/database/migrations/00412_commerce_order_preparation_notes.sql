-- +goose Up
-- A creation marker permits binding the reviewed notes only in the order's
-- original transaction. No later request may attach or change a note.
CREATE TABLE commerce.order_preparation_notes (
 order_id bigint PRIMARY KEY REFERENCES commerce.orders(id),
 creation_xid xid8 NOT NULL DEFAULT pg_current_xact_id(),
 bound boolean NOT NULL DEFAULT false,
 notes jsonb NOT NULL DEFAULT '{}'::jsonb CHECK(jsonb_typeof(notes)='object')
);

-- +goose StatementBegin
CREATE FUNCTION commerce.capture_order_preparation_marker() RETURNS trigger
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
BEGIN
 INSERT INTO commerce.order_preparation_notes(order_id) VALUES(NEW.id);
 RETURN NEW;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.capture_order_preparation_marker() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.preserve_order_preparation_notes() RETURNS trigger
 LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
BEGIN
 IF TG_OP='UPDATE' AND NOT OLD.bound AND NEW.bound
  AND OLD.creation_xid=pg_current_xact_id()
  AND (NEW.order_id,NEW.creation_xid) IS NOT DISTINCT FROM (OLD.order_id,OLD.creation_xid)
 THEN RETURN NEW; END IF;
 RAISE EXCEPTION 'Order preparation notes are immutable' USING ERRCODE='55000';
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.preserve_order_preparation_notes() FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.valid_preparation_note(value text) RETURNS boolean
 LANGUAGE sql IMMUTABLE SET search_path TO 'pg_catalog' AS $$
 SELECT value IS NOT NULL AND char_length(value) BETWEEN 1 AND 300
  AND value=btrim(value,U&'\0020\00A0\1680\2000\2001\2002\2003\2004\2005\2006\2007\2008\2009\200A\2028\2029\202F\205F\3000')
  AND value !~ U&'[\0001-\001F\007F-\009F\FFFD]';
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.valid_preparation_note(value text) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.bind_order_preparation_notes(subject uuid,target_order bigint,request_key uuid,reviewed jsonb) RETURNS bigint
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE person bigint; store bigint; line jsonb; item bigint; note jsonb; captured_notes jsonb:='{}'::jsonb;
 marker commerce.order_preparation_notes%ROWTYPE; line_count integer; seen bigint[]:='{}'::bigint[];
BEGIN
 SELECT l.person_id INTO person FROM identity.identity_links l
 WHERE l.provider_subject=subject;
 IF NOT FOUND THEN RETURN -4; END IF;
 SELECT o.store_id INTO store FROM commerce.orders o
 WHERE o.id=target_order AND o.request_id=request_key AND o.customer_person_id=person;
 IF NOT FOUND THEN RETURN -1; END IF;
 IF jsonb_typeof(reviewed) IS DISTINCT FROM 'object'
  OR reviewed->>'requestId' IS DISTINCT FROM request_key::text
  OR reviewed->>'storeId' IS DISTINCT FROM store::text
  OR jsonb_typeof(reviewed->'items') IS DISTINCT FROM 'array'
 THEN RETURN -2; END IF;
 line_count:=jsonb_array_length(reviewed->'items');
 IF line_count NOT BETWEEN 1 AND 50 OR line_count<>(SELECT count(*) FROM commerce.order_items WHERE order_id=target_order)
 THEN RETURN -2; END IF;
 FOR line IN SELECT value FROM jsonb_array_elements(reviewed->'items') LOOP
  IF jsonb_typeof(line) IS DISTINCT FROM 'object'
   OR jsonb_typeof(line->'itemId') IS DISTINCT FROM 'number'
   OR (line->>'itemId') !~ '^[1-9][0-9]{0,15}$'
  THEN RETURN -2; END IF;
  item:=(line->>'itemId')::bigint;
  IF item>9007199254740991 OR item=ANY(seen)
   OR NOT EXISTS(SELECT FROM commerce.order_items WHERE order_id=target_order AND item_id=item)
  THEN RETURN -2; END IF;
  seen:=array_append(seen,item);
  IF line ? 'preparationNote' THEN
   note:=line->'preparationNote';
   IF jsonb_typeof(note) IS DISTINCT FROM 'object' THEN RETURN -2; END IF;
   IF (SELECT count(*) FROM jsonb_object_keys(note))<>2 OR jsonb_typeof(note->'text') IS DISTINCT FROM 'string'
    OR jsonb_typeof(note->'identityVersion') IS DISTINCT FROM 'string'
    OR (note->>'identityVersion') !~ '^[a-f0-9]{64}$'
    OR NOT commerce.valid_preparation_note(note->>'text')
   THEN RETURN -2; END IF;
   captured_notes:=captured_notes||jsonb_build_object(item::text,note);
  END IF;
 END LOOP;
 SELECT * INTO marker FROM commerce.order_preparation_notes WHERE order_id=target_order FOR UPDATE;
 IF (captured_notes<>'{}'::jsonb OR EXISTS (
  SELECT FROM commerce.checkout_attempts a WHERE a.request_id=request_key
 )) AND NOT EXISTS (
  SELECT FROM commerce.checkout_attempts a WHERE a.request_id=request_key
   AND a.customer_person_id=person AND a.reviewed_body=reviewed
   AND (NOT a.closed OR marker.bound OR marker.order_id IS NULL OR marker.creation_xid<>pg_current_xact_id())
 ) THEN RETURN -1; END IF;
 IF marker.order_id IS NULL THEN
  -- Orders created before this feature can only replay without notes.
  IF captured_notes='{}'::jsonb THEN RETURN 1; END IF;
  RETURN -1;
 END IF;
 IF marker.bound THEN
  IF marker.notes=captured_notes THEN RETURN 1; END IF;
  RETURN -1;
 END IF;
 IF marker.creation_xid<>pg_current_xact_id() THEN
  IF captured_notes='{}'::jsonb THEN RETURN 1; END IF;
  RETURN -1;
 END IF;
 -- Stock locks are already held by order creation. Take policy locks in
 -- item order and retain them until the order transaction commits.
 FOR item IN SELECT key::bigint FROM jsonb_each(captured_notes) ORDER BY key::bigint LOOP
  IF NOT catalog.lock_offer_preparation_note_version(store,item,captured_notes->item::text->>'identityVersion')
  THEN RETURN -1; END IF;
 END LOOP;
 UPDATE commerce.order_preparation_notes SET bound=true,notes=captured_notes
 WHERE order_id=target_order;
 RETURN 1;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.bind_order_preparation_notes(subject uuid,target_order bigint,request_key uuid,reviewed jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.bind_order_preparation_notes(subject uuid,target_order bigint,request_key uuid,reviewed jsonb) TO scope_runtime;
