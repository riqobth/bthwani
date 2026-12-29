-- +goose Up
CREATE TABLE commerce.store_inquiries (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY CHECK(id<=9007199254740991),
 store_id bigint NOT NULL REFERENCES merchants.stores(id),
 customer_id bigint NOT NULL REFERENCES identity.people(id),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(store_id,customer_id)
);
CREATE INDEX store_inquiries_store_page ON commerce.store_inquiries(store_id,id DESC);
ALTER TABLE commerce.order_messages ALTER COLUMN order_id DROP NOT NULL;
ALTER TABLE commerce.order_messages
 ADD COLUMN inquiry_id bigint REFERENCES commerce.store_inquiries(id),
 ADD COLUMN inquiry_item_id bigint REFERENCES catalog.store_items(id),
 ADD COLUMN inquiry_item_title text,
 ADD CONSTRAINT message_scope CHECK ((order_id IS NULL) <> (inquiry_id IS NULL)),
 ADD CONSTRAINT message_item_context CHECK (
  (inquiry_item_id IS NULL AND inquiry_item_title IS NULL) OR
  (inquiry_id IS NOT NULL AND inquiry_item_id IS NOT NULL AND inquiry_item_title IS NOT NULL));
CREATE UNIQUE INDEX inquiry_message_request ON commerce.order_messages(inquiry_id,sender_id,sender_role,request_id)
 WHERE inquiry_id IS NOT NULL;
CREATE INDEX inquiry_message_page ON commerce.order_messages(inquiry_id,id DESC) WHERE inquiry_id IS NOT NULL;
CREATE TABLE commerce.inquiry_reads (
 inquiry_id bigint NOT NULL REFERENCES commerce.store_inquiries(id),
 reader_id bigint NOT NULL REFERENCES identity.people(id),
 reader_role text NOT NULL CHECK(reader_role IN ('customer','merchant')),
 through_id bigint NOT NULL REFERENCES commerce.order_messages(id),
 PRIMARY KEY(inquiry_id,reader_id,reader_role)
);

-- +goose StatementBegin
CREATE FUNCTION commerce.inquiry_actor(subject uuid,target_store bigint,merchant boolean) RETURNS bigint
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint;
BEGIN
 IF merchant THEN
  SELECT m.person_id INTO actor FROM merchants.store_owners o
   JOIN merchants.merchants m ON m.id=o.merchant_id AND m.state='active'
   JOIN identity.identity_links l ON l.person_id=m.person_id
   JOIN identity.store_access_grants g ON g.person_id=m.person_id AND g.store_id=o.store_id AND g.revoked_at IS NULL
   WHERE o.store_id=target_store AND l.provider_subject=subject FOR SHARE OF o,m,l,g;
 ELSE
  SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject FOR SHARE;
 END IF;
 RETURN actor;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.inquiry_actor(subject uuid,target_store bigint,merchant boolean) FROM PUBLIC;
-- +goose StatementBegin
CREATE FUNCTION commerce.inquiry_message_json(m commerce.order_messages) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('id',m.id,'role',m.sender_role,'body',m.body,'sentAt',m.sent_at)
  || CASE WHEN m.inquiry_item_id IS NULL THEN '{}'::jsonb ELSE
   jsonb_build_object('itemId',m.inquiry_item_id,'itemTitle',m.inquiry_item_title) END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.inquiry_message_json(m commerce.order_messages) FROM PUBLIC;
-- +goose StatementBegin
CREATE FUNCTION commerce.inquiry_page(subject uuid,target_store bigint,target_inquiry bigint,merchant boolean,before_id bigint) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; thread bigint; result jsonb;
BEGIN
 actor:=commerce.inquiry_actor(subject,target_store,merchant);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT id INTO thread FROM commerce.store_inquiries WHERE store_id=target_store
  AND CASE WHEN merchant THEN id=target_inquiry ELSE customer_id=actor END;
 IF thread IS NULL AND (merchant OR NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=target_store)) THEN
  RETURN '404'::jsonb;
 END IF;
 WITH page AS MATERIALIZED (
  SELECT * FROM commerce.order_messages WHERE inquiry_id=thread AND (before_id IS NULL OR id<before_id)
  ORDER BY id DESC LIMIT 51
 )
 SELECT jsonb_build_object('inquiryId',thread,'items',coalesce((
  SELECT jsonb_agg(commerce.inquiry_message_json(p::commerce.order_messages) ORDER BY p.id DESC)
  FROM (SELECT * FROM page ORDER BY id DESC LIMIT 50) p),'[]'::jsonb),
  'more',(SELECT count(*)>50 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.inquiry_page(subject uuid,target_store bigint,target_inquiry bigint,merchant boolean,before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.inquiry_page(subject uuid,target_store bigint,target_inquiry bigint,merchant boolean,before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.send_inquiry(subject uuid,target_store bigint,target_inquiry bigint,merchant boolean, request_key uuid,message text,item bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; thread bigint; role_name text; existing commerce.order_messages%ROWTYPE; item_title text;
BEGIN
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR
  message IS NULL OR char_length(message) NOT BETWEEN 1 AND 1000 OR message<>btrim(message)
  OR message ~ '[[:cntrl:]]' THEN RETURN '400'::jsonb; END IF;
 actor:=commerce.inquiry_actor(subject,target_store,merchant);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 role_name:=CASE WHEN merchant THEN 'merchant' ELSE 'customer' END;
 IF merchant THEN
  SELECT id INTO thread FROM commerce.store_inquiries WHERE id=target_inquiry AND store_id=target_store;
  IF thread IS NULL THEN RETURN '404'::jsonb; END IF;
 ELSE
  PERFORM pg_advisory_xact_lock(hashtextextended('bthwani.inquiry:'||target_store||':'||actor,0));
  SELECT id INTO thread FROM commerce.store_inquiries WHERE store_id=target_store AND customer_id=actor;
 END IF;
 IF thread IS NOT NULL THEN
  PERFORM pg_advisory_xact_lock(hashtextextended('bthwani.inquiry.thread:'||thread,0));
  SELECT * INTO existing FROM commerce.order_messages WHERE inquiry_id=thread AND sender_id=actor
   AND sender_role=role_name AND request_id=request_key;
  IF FOUND THEN
   IF existing.body<>message OR existing.inquiry_item_id IS DISTINCT FROM item THEN RETURN '409'::jsonb; END IF;
   RETURN commerce.inquiry_message_json(existing);
  END IF;
 END IF;
 IF NOT EXISTS(SELECT FROM merchants.published_stores WHERE id=target_store) THEN RETURN '409'::jsonb; END IF;
 IF item IS NOT NULL THEN
  SELECT p.title INTO item_title FROM catalog.public_store_items p WHERE id=item AND store_id=target_store;
  IF NOT FOUND THEN RETURN '404'::jsonb; END IF;
 END IF;
 IF thread IS NULL THEN
  INSERT INTO commerce.store_inquiries(store_id,customer_id) VALUES(target_store,actor) RETURNING id INTO thread;
 END IF;
 INSERT INTO commerce.order_messages(inquiry_id,sender_id,sender_role,request_id,body,inquiry_item_id,inquiry_item_title)
  VALUES(thread,actor,role_name,request_key,message,item,item_title) RETURNING * INTO existing;
 RETURN commerce.inquiry_message_json(existing);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.send_inquiry(subject uuid,target_store bigint,target_inquiry bigint,merchant boolean, request_key uuid,message text,item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.send_inquiry(subject uuid,target_store bigint,target_inquiry bigint,merchant boolean, request_key uuid,message text,item bigint) TO scope_runtime;
-- +goose StatementBegin
CREATE FUNCTION commerce.mark_inquiry_read(subject uuid,target_store bigint,target_inquiry bigint,merchant boolean,through_message bigint) RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; thread bigint;
BEGIN
 actor:=commerce.inquiry_actor(subject,target_store,merchant);
 IF actor IS NULL THEN RETURN 404; END IF;
 SELECT id INTO thread FROM commerce.store_inquiries WHERE store_id=target_store
  AND CASE WHEN merchant THEN id=target_inquiry ELSE customer_id=actor END;
 IF thread IS NULL OR NOT EXISTS(SELECT FROM commerce.order_messages WHERE id=through_message AND inquiry_id=thread) THEN RETURN 404; END IF;
 INSERT INTO commerce.inquiry_reads(inquiry_id,reader_id,reader_role,through_id)
  VALUES(thread,actor,CASE WHEN merchant THEN 'merchant' ELSE 'customer' END,through_message)
 ON CONFLICT(inquiry_id,reader_id,reader_role) DO UPDATE SET through_id=greatest(commerce.inquiry_reads.through_id,excluded.through_id);
 RETURN 200;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.mark_inquiry_read(subject uuid,target_store bigint,target_inquiry bigint,merchant boolean,through_message bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.mark_inquiry_read(subject uuid,target_store bigint,target_inquiry bigint,merchant boolean,through_message bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.inquiry_inbox(subject uuid,target_store bigint,before_id bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; result jsonb;
BEGIN
 actor:=commerce.inquiry_actor(subject,target_store,true);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 WITH page AS MATERIALIZED (
  SELECT i.id,m.id AS latest_id,m.body,m.sent_at,
   coalesce(r.through_id,0)<m.id AND m.sender_role='customer' AS unread
  FROM commerce.store_inquiries i
  JOIN LATERAL (SELECT * FROM commerce.order_messages WHERE inquiry_id=i.id ORDER BY id DESC LIMIT 1) m ON true
  LEFT JOIN commerce.inquiry_reads r ON r.inquiry_id=i.id AND r.reader_id=actor AND r.reader_role='merchant'
  WHERE i.store_id=target_store AND (before_id IS NULL OR i.id<before_id)
  ORDER BY i.id DESC LIMIT 51
 )
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(to_jsonb(p) ORDER BY p.id DESC)
  FROM (SELECT id,latest_id AS "latestId",body,sent_at AS "sentAt",unread FROM page ORDER BY id DESC LIMIT 50) p),'[]'::jsonb),
  'more',(SELECT count(*)>50 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.inquiry_inbox(subject uuid,target_store bigint,before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.inquiry_inbox(subject uuid,target_store bigint,before_id bigint) TO scope_runtime;
