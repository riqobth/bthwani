-- +goose Up
CREATE TABLE commerce.order_message_audio (
    message_id bigint PRIMARY KEY REFERENCES commerce.order_messages(id),
    media_type text NOT NULL CHECK (media_type IN ('audio/mp4','audio/webm','audio/ogg')),
    content bytea NOT NULL CHECK (octet_length(content) BETWEEN 12 AND 1048576),
    CHECK ((media_type='audio/mp4' AND substring(content from 5 for 4)=decode('66747970','hex'))
        OR (media_type='audio/webm' AND substring(content from 1 for 4)=decode('1a45dfa3','hex'))
        OR (media_type='audio/ogg' AND substring(content from 1 for 4)=decode('4f676753','hex')
            AND position(decode('4f70757348656164','hex') in substring(content from 1 for 128))>0))
);
REVOKE ALL ON commerce.order_message_audio FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE OR REPLACE FUNCTION commerce.order_message_json(m commerce.order_messages)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
    SELECT jsonb_build_object('id',m.id,'role',m.sender_role,'body',m.body,'sentAt',m.sent_at)
        || CASE WHEN EXISTS(SELECT 1 FROM commerce.order_message_audio a WHERE a.message_id=m.id)
                THEN '{"audio":true}'::jsonb ELSE '{}'::jsonb END;
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.send_order_audio(subject uuid,target_order bigint,target_store bigint,
    request_key uuid, media text, content bytea)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor bigint; role_name text; existing commerce.order_messages%ROWTYPE; result jsonb; stored commerce.order_message_audio%ROWTYPE;
BEGIN
    IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
       OR media IS NULL OR media NOT IN ('audio/mp4','audio/webm','audio/ogg')
       OR content IS NULL OR octet_length(content) NOT BETWEEN 12 AND 1048576 THEN RETURN '400'::jsonb; END IF;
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

-- +goose StatementBegin
CREATE FUNCTION commerce.read_order_audio(subject uuid,target_order bigint,target_store bigint,target_message bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE result jsonb;
BEGIN
    IF commerce.order_message_actor(subject,target_order,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
    SELECT jsonb_build_object('mediaType',a.media_type,'base64',replace(encode(a.content,'base64'),E'\n',''))
        INTO result FROM commerce.order_message_audio a JOIN commerce.order_messages m ON m.id=a.message_id
        WHERE m.order_id=target_order AND m.id=target_message;
    IF result IS NULL THEN RETURN '404'::jsonb; END IF;
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.send_order_audio(uuid,bigint,bigint,uuid,text,bytea),
    commerce.read_order_audio(uuid,bigint,bigint,bigint) FROM PUBLIC,scope_runtime;
GRANT EXECUTE ON FUNCTION commerce.send_order_audio(uuid,bigint,bigint,uuid,text,bytea),
    commerce.read_order_audio(uuid,bigint,bigint,bigint) TO scope_runtime;

-- +goose Down
-- Forward recovery preserves private order conversation records.
