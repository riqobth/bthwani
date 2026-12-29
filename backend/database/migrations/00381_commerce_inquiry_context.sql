-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.send_inquiry(subject uuid,target_store bigint,target_inquiry bigint,merchant boolean, request_key uuid,message text,item bigint) RETURNS jsonb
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
  SELECT coalesce((SELECT p.title FROM catalog.public_store_items p WHERE p.id=item AND p.store_id=target_store),
   catalog.public_variable_offer(target_store,item)->>'title') INTO item_title;
  IF item_title IS NULL THEN RETURN '404'::jsonb; END IF;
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
CREATE OR REPLACE FUNCTION commerce.inquiry_inbox(subject uuid,target_store bigint,before_id bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; result jsonb;
BEGIN
 actor:=commerce.inquiry_actor(subject,target_store,true);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 WITH page AS MATERIALIZED (
  SELECT i.id,m.id AS latest_id,m.body,m.sent_at,
   EXISTS(SELECT FROM commerce.order_messages unseen WHERE unseen.inquiry_id=i.id
    AND unseen.sender_role='customer' AND unseen.id>coalesce(r.through_id,0)) AS unread
  FROM commerce.store_inquiries i
  JOIN LATERAL (SELECT * FROM commerce.order_messages WHERE inquiry_id=i.id ORDER BY id DESC LIMIT 1) m ON true
  LEFT JOIN commerce.inquiry_reads r ON r.inquiry_id=i.id AND r.reader_id=actor AND r.reader_role='merchant'
  WHERE i.store_id=target_store AND (before_id IS NULL OR m.id<before_id)
  ORDER BY m.id DESC LIMIT 51
 )
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(to_jsonb(p) ORDER BY p."latestId" DESC)
  FROM (SELECT id,latest_id AS "latestId",body,sent_at AS "sentAt",unread FROM page ORDER BY latest_id DESC LIMIT 50) p),'[]'::jsonb),
  'more',(SELECT count(*)>50 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.inquiry_inbox(subject uuid,target_store bigint,before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.inquiry_inbox(subject uuid,target_store bigint,before_id bigint) TO scope_runtime;
