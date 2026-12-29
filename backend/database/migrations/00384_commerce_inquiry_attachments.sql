-- +goose Up
-- Inquiry and order attachments share the same message identity and storage.
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.inquiry_message_json(m commerce.order_messages) RETURNS jsonb
 LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT commerce.order_message_json(m)
  || CASE WHEN m.inquiry_item_id IS NULL THEN '{}'::jsonb ELSE
   jsonb_build_object('itemId',m.inquiry_item_id,'itemTitle',m.inquiry_item_title) END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.inquiry_message_json(m commerce.order_messages) FROM PUBLIC;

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
    OR EXISTS(SELECT FROM commerce.order_message_documents WHERE message_id=existing.id) THEN RETURN '409'::jsonb; END IF;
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
CREATE FUNCTION commerce.send_inquiry_attachment(subject uuid,target_store bigint,target_inquiry bigint,merchant boolean,request_key uuid,media text,content bytea,item bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; thread bigint; role_name text; existing commerce.order_messages%ROWTYPE;
 stored bytea; stored_media text; result jsonb; label text;
BEGIN
 IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
  OR content IS NULL OR octet_length(content) NOT BETWEEN 12 AND 1048576 OR media IS NULL THEN
  RETURN '400'::jsonb;
 END IF;
 IF media='application/pdf' THEN
  IF substring(content from 1 for 5)<>decode('255044462d','hex') OR
   position(decode('2525454f46','hex') in substring(content from greatest(1,octet_length(content)-1023)))=0 THEN
   RETURN '400'::jsonb;
  END IF;
  label:='مستند PDF';
 ELSIF media IN ('audio/mp4','audio/webm','audio/ogg') THEN
  IF NOT ((media='audio/mp4' AND substring(content from 5 for 4)=decode('66747970','hex'))
   OR (media='audio/webm' AND substring(content from 1 for 4)=decode('1a45dfa3','hex'))
   OR (media='audio/ogg' AND substring(content from 1 for 4)=decode('4f676753','hex')
    AND position(decode('4f70757348656164','hex') in substring(content from 1 for 128))>0)) THEN
   RETURN '400'::jsonb;
  END IF;
  label:='رسالة صوتية';
 ELSE
  RETURN '400'::jsonb;
 END IF;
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
  SELECT * INTO existing FROM commerce.order_messages WHERE inquiry_id=thread
   AND sender_id=actor AND sender_role=role_name AND request_id=request_key;
  IF FOUND THEN
   IF existing.inquiry_item_id IS DISTINCT FROM item THEN RETURN '409'::jsonb; END IF;
   IF media='application/pdf' THEN
    SELECT d.content INTO stored FROM commerce.order_message_documents d WHERE d.message_id=existing.id;
    IF NOT FOUND OR stored<>content THEN RETURN '409'::jsonb; END IF;
   ELSE
    SELECT a.content,a.media_type INTO stored,stored_media FROM commerce.order_message_audio a WHERE a.message_id=existing.id;
    IF NOT FOUND OR stored<>content OR stored_media<>media THEN RETURN '409'::jsonb; END IF;
   END IF;
   RETURN commerce.inquiry_message_json(existing);
  END IF;
 END IF;
 -- send_inquiry owns publication, item validation and message creation.
 result:=commerce.send_inquiry(subject,target_store,target_inquiry,merchant,request_key,label,item);
 IF jsonb_typeof(result)<>'object' THEN RETURN result; END IF;
 IF media='application/pdf' THEN
  INSERT INTO commerce.order_message_documents(message_id,content) VALUES ((result->>'id')::bigint,content);
 ELSE
  INSERT INTO commerce.order_message_audio(message_id,media_type,content) VALUES ((result->>'id')::bigint,media,content);
 END IF;
 SELECT * INTO existing FROM commerce.order_messages WHERE id=(result->>'id')::bigint;
 RETURN commerce.inquiry_message_json(existing);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.send_inquiry_attachment(subject uuid,target_store bigint,target_inquiry bigint,merchant boolean,request_key uuid,media text,content bytea,item bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.send_inquiry_attachment(subject uuid,target_store bigint,target_inquiry bigint,merchant boolean,request_key uuid,media text,content bytea,item bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.read_inquiry_attachment(subject uuid,target_store bigint,target_inquiry bigint,merchant boolean,target_message bigint,media text) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; thread bigint; result jsonb;
BEGIN
 actor:=commerce.inquiry_actor(subject,target_store,merchant);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 SELECT id INTO thread FROM commerce.store_inquiries WHERE store_id=target_store
  AND CASE WHEN merchant THEN id=target_inquiry ELSE customer_id=actor END;
 IF thread IS NULL THEN RETURN '404'::jsonb; END IF;
 IF media='audio' THEN
  SELECT jsonb_build_object('mediaType',a.media_type,'base64',replace(encode(a.content,'base64'),E'\n',''))
   INTO result FROM commerce.order_message_audio a JOIN commerce.order_messages m ON m.id=a.message_id
   WHERE m.inquiry_id=thread AND m.id=target_message;
 ELSIF media='document' THEN
  SELECT jsonb_build_object('mediaType','application/pdf','base64',replace(encode(d.content,'base64'),E'\n',''))
   INTO result FROM commerce.order_message_documents d JOIN commerce.order_messages m ON m.id=d.message_id
   WHERE m.inquiry_id=thread AND m.id=target_message;
 END IF;
 IF result IS NULL THEN RETURN '404'::jsonb; END IF;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.read_inquiry_attachment(subject uuid,target_store bigint,target_inquiry bigint,merchant boolean,target_message bigint,media text) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.read_inquiry_attachment(subject uuid,target_store bigint,target_inquiry bigint,merchant boolean,target_message bigint,media text) TO scope_runtime;
