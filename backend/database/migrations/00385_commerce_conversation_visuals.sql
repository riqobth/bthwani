-- +goose Up
-- Images and recorded video use the same bounded message journal as audio and PDF.
-- These checks validate the container signature. Clients must decode and remove metadata
-- before submitting visual media. A signature alone cannot establish safe decoding.
-- +goose StatementBegin
CREATE FUNCTION commerce.valid_conversation_visual(media text,content bytea) RETURNS boolean
 LANGUAGE sql IMMUTABLE SET search_path TO 'pg_catalog' AS $$
 SELECT coalesce(octet_length(content) BETWEEN 12 AND 1048576 AND CASE media
  WHEN 'image/jpeg' THEN substring(content from 1 for 3)=decode('ffd8ff','hex')
   AND substring(content from octet_length(content)-1)=decode('ffd9','hex')
  WHEN 'image/png' THEN substring(content from 1 for 8)=decode('89504e470d0a1a0a','hex')
   AND substring(content from octet_length(content)-11)=decode('0000000049454e44ae426082','hex')
  WHEN 'video/mp4' THEN substring(content from 5 for 4)=decode('66747970','hex')
   AND substring(content from 9 for 4) IN (decode('69736f6d','hex'),decode('69736f32','hex'),
    decode('6d703431','hex'),decode('6d703432','hex'),decode('61766331','hex'),decode('4d345620','hex'))
   AND position(decode('6d6f6f76','hex') in content)>0
   AND position(decode('6d646174','hex') in content)>0
  ELSE false END,false);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.valid_conversation_visual(media text,content bytea) FROM PUBLIC;
CREATE TABLE commerce.order_message_visuals (
 message_id bigint PRIMARY KEY REFERENCES commerce.order_messages(id),
 media_type text NOT NULL,
 content bytea NOT NULL,
 input_digest bytea NOT NULL CHECK(octet_length(input_digest)=32),
 CHECK(commerce.valid_conversation_visual(media_type,content))
);

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.order_message_json(m commerce.order_messages) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT jsonb_build_object('id',m.id,'role',m.sender_role,'body',m.body,'sentAt',m.sent_at)
  || CASE WHEN EXISTS(SELECT FROM commerce.order_message_audio WHERE message_id=m.id)
      THEN '{"audio":true}'::jsonb ELSE '{}'::jsonb END
  || CASE WHEN EXISTS(SELECT FROM commerce.order_message_documents WHERE message_id=m.id)
      THEN '{"document":true}'::jsonb ELSE '{}'::jsonb END
  || coalesce((SELECT CASE WHEN media_type='video/mp4' THEN '{"video":true}'::jsonb
       ELSE '{"image":true}'::jsonb END FROM commerce.order_message_visuals WHERE message_id=m.id),'{}'::jsonb);
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.order_message_json(m commerce.order_messages) FROM PUBLIC;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.send_order_message(subject uuid, target_order bigint, target_store bigint, request_key uuid, message text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; role_name text; existing commerce.order_messages%ROWTYPE; order_state text;
BEGIN
    IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid OR
       message IS NULL OR char_length(message) NOT BETWEEN 1 AND 1000 OR message<>btrim(message)
       OR message ~ '[[:cntrl:]]' THEN RETURN '400'::jsonb; END IF;
    actor:=commerce.order_message_actor(subject,target_order,target_store);
    IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
    role_name:=CASE WHEN target_store IS NULL THEN 'customer' ELSE 'merchant' END;
    -- Serialize sends on this order without upgrading the shared order lock.
    PERFORM pg_advisory_xact_lock(81080, (target_order % 2147483647)::integer);
    SELECT * INTO existing FROM commerce.order_messages WHERE order_id=target_order
        AND sender_id=actor AND sender_role=role_name AND request_id=request_key;
    IF FOUND THEN
        IF existing.body<>message
            OR EXISTS(SELECT FROM commerce.order_message_audio WHERE message_id=existing.id)
            OR EXISTS(SELECT FROM commerce.order_message_documents WHERE message_id=existing.id)
            OR EXISTS(SELECT FROM commerce.order_message_visuals WHERE message_id=existing.id)
        THEN RETURN '409'::jsonb; END IF;
        RETURN commerce.order_message_json(existing);
    END IF;
    SELECT status INTO order_state FROM commerce.orders WHERE id=target_order;
    IF order_state NOT IN ('pending','accepted','ready') THEN RETURN '409'::jsonb; END IF;
    INSERT INTO commerce.order_messages(order_id,sender_id,sender_role,request_id,body)
        VALUES(target_order,actor,role_name,request_key,message) RETURNING * INTO existing;
    RETURN commerce.order_message_json(existing);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.send_order_message(subject uuid, target_order bigint, target_store bigint, request_key uuid, message text) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.send_order_message(subject uuid, target_order bigint, target_store bigint, request_key uuid, message text) TO scope_runtime;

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
   IF existing.body<>message OR existing.inquiry_item_id IS DISTINCT FROM item
    OR EXISTS(SELECT FROM commerce.order_message_audio WHERE message_id=existing.id)
    OR EXISTS(SELECT FROM commerce.order_message_documents WHERE message_id=existing.id)
    OR EXISTS(SELECT FROM commerce.order_message_visuals WHERE message_id=existing.id) THEN RETURN '409'::jsonb; END IF;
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
CREATE FUNCTION commerce.send_order_visual(subject uuid,target_order bigint,target_store bigint,request_key uuid,media text,content bytea,input_digest bytea) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; role_name text; existing commerce.order_messages%ROWTYPE;
 stored commerce.order_message_visuals%ROWTYPE; result jsonb; label text;
BEGIN
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
  OR input_digest IS NULL OR octet_length(input_digest)<>32
  OR NOT commerce.valid_conversation_visual(media,content) THEN RETURN '400'::jsonb; END IF;
 actor:=commerce.order_message_actor(subject,target_order,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 role_name:=CASE WHEN target_store IS NULL THEN 'customer' ELSE 'merchant' END;
 PERFORM pg_advisory_xact_lock(81080,(target_order % 2147483647)::integer);
 SELECT * INTO existing FROM commerce.order_messages WHERE order_id=target_order
  AND sender_id=actor AND sender_role=role_name AND request_id=request_key;
 IF FOUND THEN
  SELECT * INTO stored FROM commerce.order_message_visuals WHERE message_id=existing.id;
  IF NOT FOUND OR stored.media_type<>media OR stored.input_digest<>input_digest THEN RETURN '409'::jsonb; END IF;
  RETURN commerce.order_message_json(existing);
 END IF;
 label:=CASE WHEN media='video/mp4' THEN 'فيديو مسجل' ELSE 'صورة' END;
 result:=commerce.send_order_message(subject,target_order,target_store,request_key,label);
 IF jsonb_typeof(result)<>'object' THEN RETURN result; END IF;
 INSERT INTO commerce.order_message_visuals(message_id,media_type,content,input_digest)
  VALUES ((result->>'id')::bigint,media,content,input_digest);
 SELECT * INTO existing FROM commerce.order_messages WHERE id=(result->>'id')::bigint;
 RETURN commerce.order_message_json(existing);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.send_order_visual(subject uuid,target_order bigint,target_store bigint,request_key uuid,media text,content bytea,input_digest bytea) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.send_order_visual(subject uuid,target_order bigint,target_store bigint,request_key uuid,media text,content bytea,input_digest bytea) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.send_inquiry_visual(subject uuid,target_store bigint,target_inquiry bigint,merchant boolean,request_key uuid,media text,content bytea,input_digest bytea,item bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; thread bigint; role_name text; existing commerce.order_messages%ROWTYPE;
 stored commerce.order_message_visuals%ROWTYPE; result jsonb; label text;
BEGIN
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
  OR input_digest IS NULL OR octet_length(input_digest)<>32
  OR NOT commerce.valid_conversation_visual(media,content) THEN RETURN '400'::jsonb; END IF;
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
   SELECT * INTO stored FROM commerce.order_message_visuals WHERE message_id=existing.id;
   IF NOT FOUND OR stored.media_type<>media OR stored.input_digest<>input_digest
    OR existing.inquiry_item_id IS DISTINCT FROM item THEN RETURN '409'::jsonb; END IF;
   RETURN commerce.inquiry_message_json(existing);
  END IF;
 END IF;
 label:=CASE WHEN media='video/mp4' THEN 'فيديو مسجل' ELSE 'صورة' END;
 result:=commerce.send_inquiry(subject,target_store,target_inquiry,merchant,request_key,label,item);
 IF jsonb_typeof(result)<>'object' THEN RETURN result; END IF;
 INSERT INTO commerce.order_message_visuals(message_id,media_type,content,input_digest)
  VALUES ((result->>'id')::bigint,media,content,input_digest);
 SELECT * INTO existing FROM commerce.order_messages WHERE id=(result->>'id')::bigint;
 RETURN commerce.inquiry_message_json(existing);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.send_inquiry_visual(subject uuid,target_store bigint,target_inquiry bigint,merchant boolean,request_key uuid,media text,content bytea,input_digest bytea,item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.send_inquiry_visual(subject uuid,target_store bigint,target_inquiry bigint,merchant boolean,request_key uuid,media text,content bytea,input_digest bytea,item bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.read_order_visual(subject uuid,target_order bigint,target_store bigint,target_message bigint,kind text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; result jsonb;
BEGIN
 actor:=commerce.order_message_actor(subject,target_order,target_store);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT jsonb_build_object('mediaType',v.media_type,'base64',replace(encode(v.content,'base64'),E'\n',''))
  INTO result FROM commerce.order_message_visuals v JOIN commerce.order_messages m ON m.id=v.message_id
  WHERE m.order_id=target_order AND m.id=target_message
   AND ((kind='video' AND v.media_type='video/mp4') OR (kind='image' AND v.media_type IN ('image/jpeg','image/png')));
 IF result IS NULL THEN RETURN '404'::jsonb; END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.read_order_visual(subject uuid,target_order bigint,target_store bigint,target_message bigint,kind text) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.read_order_visual(subject uuid,target_order bigint,target_store bigint,target_message bigint,kind text) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.read_inquiry_visual(subject uuid,target_store bigint,target_inquiry bigint,merchant boolean,target_message bigint,kind text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; thread bigint; result jsonb;
BEGIN
 actor:=commerce.inquiry_actor(subject,target_store,merchant);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT id INTO thread FROM commerce.store_inquiries WHERE store_id=target_store
  AND CASE WHEN merchant THEN id=target_inquiry ELSE customer_id=actor END;
 IF thread IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT jsonb_build_object('mediaType',v.media_type,'base64',replace(encode(v.content,'base64'),E'\n',''))
  INTO result FROM commerce.order_message_visuals v JOIN commerce.order_messages m ON m.id=v.message_id
  WHERE m.inquiry_id=thread AND m.id=target_message
   AND ((kind='video' AND v.media_type='video/mp4') OR (kind='image' AND v.media_type IN ('image/jpeg','image/png')));
 IF result IS NULL THEN RETURN '404'::jsonb; END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.read_inquiry_visual(subject uuid,target_store bigint,target_inquiry bigint,merchant boolean,target_message bigint,kind text) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.read_inquiry_visual(subject uuid,target_store bigint,target_inquiry bigint,merchant boolean,target_message bigint,kind text) TO scope_runtime;
