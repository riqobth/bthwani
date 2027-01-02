-- +goose Up
-- Raise order conversation audio, PDF, and visual attachment ceiling from 1 MiB to 5 MiB.
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.send_order_audio(subject uuid, target_order bigint, target_store bigint, request_key uuid, media text, content bytea) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; role_name text; existing commerce.order_messages%ROWTYPE; result jsonb; stored commerce.order_message_audio%ROWTYPE;
BEGIN
    IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
       OR media IS NULL OR media NOT IN ('audio/mp4','audio/webm','audio/ogg')
       OR content IS NULL OR octet_length(content) NOT BETWEEN 12 AND 5242880 THEN RETURN '400'::jsonb; END IF;
    actor:=commerce.order_message_actor(subject,target_order,target_store);
    IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
    role_name:=CASE WHEN target_store IS NULL THEN 'customer' ELSE 'merchant' END;
    PERFORM pg_advisory_xact_lock(81080, (target_order % 2147483647)::integer);
    SELECT * INTO existing FROM commerce.order_messages WHERE order_id=target_order
        AND sender_id=actor AND sender_role=role_name AND request_id=request_key;
    IF FOUND THEN
        SELECT * INTO stored FROM commerce.order_message_audio WHERE message_id=existing.id;
        IF NOT FOUND OR stored.media_type<>media OR stored.content<>content THEN RETURN '409'::jsonb; END IF;
        RETURN commerce.order_message_json(existing);
    END IF;
    result:=commerce.send_order_message(subject,target_order,target_store,request_key,'رسالة صوتية');
    IF jsonb_typeof(result)<>'object' THEN RETURN result; END IF;
    INSERT INTO commerce.order_message_audio(message_id,media_type,content)
        VALUES ((result->>'id')::bigint,media,content);
    SELECT * INTO existing FROM commerce.order_messages WHERE id=(result->>'id')::bigint;
    RETURN commerce.order_message_json(existing);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.send_order_audio(subject uuid, target_order bigint, target_store bigint, request_key uuid, media text, content bytea) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.send_order_audio(subject uuid, target_order bigint, target_store bigint, request_key uuid, media text, content bytea) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.send_order_document(subject uuid, target_order bigint, target_store bigint, request_key uuid, content bytea) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; role_name text; existing commerce.order_messages%ROWTYPE; stored bytea; result jsonb;
BEGIN
    IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
       OR content IS NULL OR octet_length(content) NOT BETWEEN 12 AND 5242880 THEN RETURN '400'::jsonb; END IF;
    IF substring(content from 1 for 5)<>decode('255044462d','hex')
       OR position(decode('2525454f46','hex') in substring(content from greatest(1,octet_length(content)-1023)))=0 THEN
        RETURN '400'::jsonb;
    END IF;
    actor:=commerce.order_message_actor(subject,target_order,target_store);
    IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
    role_name:=CASE WHEN target_store IS NULL THEN 'customer' ELSE 'merchant' END;
    PERFORM pg_advisory_xact_lock(81080,(target_order % 2147483647)::integer);
    SELECT * INTO existing FROM commerce.order_messages WHERE order_id=target_order
        AND sender_id=actor AND sender_role=role_name AND request_id=request_key;
    IF FOUND THEN
        SELECT d.content INTO stored FROM commerce.order_message_documents d WHERE d.message_id=existing.id;
        IF NOT FOUND OR stored<>content THEN RETURN '409'::jsonb; END IF;
        RETURN commerce.order_message_json(existing);
    END IF;
    result:=commerce.send_order_message(subject,target_order,target_store,request_key,'مستند PDF');
    IF jsonb_typeof(result)<>'object' THEN RETURN result; END IF;
    INSERT INTO commerce.order_message_documents(message_id,content) VALUES ((result->>'id')::bigint,content);
    SELECT * INTO existing FROM commerce.order_messages WHERE id=(result->>'id')::bigint;
    RETURN commerce.order_message_json(existing);
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.send_order_document(subject uuid, target_order bigint, target_store bigint, request_key uuid, content bytea) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.send_order_document(subject uuid, target_order bigint, target_store bigint, request_key uuid, content bytea) TO scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.valid_conversation_visual(media text,content bytea) RETURNS boolean
 LANGUAGE sql IMMUTABLE SET search_path TO 'pg_catalog' AS $$
 SELECT coalesce(octet_length(content) BETWEEN 12 AND 5242880 AND CASE media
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

-- +goose Down
-- Rollback intentionally omitted for safety when larger attachments may already exist.
