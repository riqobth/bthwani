-- +goose Up
SET LOCAL check_function_bodies = off;

-- +goose StatementBegin
CREATE FUNCTION commerce.mark_order_messages_read(subject uuid, target_order bigint, target_store bigint, through_message bigint) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; role_name text;
BEGIN
    actor:=commerce.order_message_actor(subject,target_order,target_store);
    IF actor IS NULL THEN RETURN 404; END IF;
    IF NOT EXISTS (SELECT FROM commerce.order_messages WHERE id=through_message AND order_id=target_order) THEN RETURN 404; END IF;
    role_name:=CASE WHEN target_store IS NULL THEN 'customer' ELSE 'merchant' END;
    INSERT INTO commerce.order_message_reads(order_id,reader_id,reader_role,through_id)
        VALUES(target_order,actor,role_name,through_message)
    ON CONFLICT (order_id,reader_id,reader_role) DO UPDATE
        SET through_id=greatest(commerce.order_message_reads.through_id,excluded.through_id);
    RETURN 200;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.mark_order_messages_read(subject uuid, target_order bigint, target_store bigint, through_message bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.mark_order_messages_read(subject uuid, target_order bigint, target_store bigint, through_message bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.order_message_actor(subject uuid, target_order bigint, target_store bigint) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint;
BEGIN
    IF target_store IS NULL THEN
        SELECT l.person_id INTO actor FROM commerce.orders o
        JOIN identity.identity_links l ON l.person_id=o.customer_person_id
        WHERE o.id=target_order AND l.provider_subject=subject FOR SHARE OF o,l;
    ELSE
        SELECT m.person_id INTO actor FROM commerce.orders o
        JOIN merchants.store_owners so ON so.store_id=o.store_id
        JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
        JOIN identity.identity_links l ON l.person_id=m.person_id
        JOIN identity.store_access_grants g ON g.store_id=o.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
        WHERE o.id=target_order AND o.store_id=target_store AND l.provider_subject=subject
        FOR SHARE OF o,so,m,l,g;
    END IF;
    RETURN actor;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.order_message_actor(subject uuid, target_order bigint, target_store bigint) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.order_message_json(m commerce.order_messages) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO 'pg_catalog'
    AS $$
    SELECT jsonb_build_object('id',m.id,'role',m.sender_role,'body',m.body,'sentAt',m.sent_at)
        || CASE WHEN EXISTS(SELECT 1 FROM commerce.order_message_audio a WHERE a.message_id=m.id)
                THEN '{"audio":true}'::jsonb ELSE '{}'::jsonb END
        || CASE WHEN EXISTS(SELECT 1 FROM commerce.order_message_documents d WHERE d.message_id=m.id)
                THEN '{"document":true}'::jsonb ELSE '{}'::jsonb END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.order_message_json(m commerce.order_messages) FROM PUBLIC;

-- +goose StatementBegin
CREATE FUNCTION commerce.order_message_notification_history(subject uuid, target_store bigint, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; role_name text; result jsonb;
BEGIN
    IF target_store IS NULL THEN
        SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject;
        role_name:='customer';
    ELSE
        SELECT m.person_id INTO actor FROM merchants.store_owners so
        JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
        JOIN identity.identity_links l ON l.person_id=m.person_id
        JOIN identity.store_access_grants g ON g.store_id=so.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
        WHERE so.store_id=target_store AND l.provider_subject=subject
        FOR SHARE OF so,m,l,g;
        role_name:='merchant';
    END IF;
    IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
    WITH page AS MATERIALIZED (
        SELECT m.id,m.order_id,m.sent_at,coalesce(r.through_id>=m.id,false) AS is_read
        FROM commerce.order_messages m JOIN commerce.orders o ON o.id=m.order_id
        LEFT JOIN commerce.order_message_reads r ON r.order_id=o.id AND r.reader_id=actor AND r.reader_role=role_name
        WHERE m.sender_role<>role_name AND (before_id IS NULL OR m.id<before_id)
          AND ((target_store IS NULL AND o.customer_person_id=actor) OR (target_store IS NOT NULL AND o.store_id=target_store))
        ORDER BY m.id DESC LIMIT 21
    )
    SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(jsonb_build_object(
        'id',p.id,'orderId',p.order_id,'sentAt',p.sent_at,'read',p.is_read) ORDER BY p.id DESC)
        FROM (SELECT * FROM page ORDER BY id DESC LIMIT 20) p),'[]'::jsonb),
        'more',(SELECT count(*)>20 FROM page)) INTO result;
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.order_message_notification_history(subject uuid, target_store bigint, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.order_message_notification_history(subject uuid, target_store bigint, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.read_order_audio(subject uuid, target_order bigint, target_store bigint, target_message bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION commerce.read_order_audio(subject uuid, target_order bigint, target_store bigint, target_message bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.read_order_audio(subject uuid, target_order bigint, target_store bigint, target_message bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.read_order_document(subject uuid, target_order bigint, target_store bigint, target_message bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
    IF commerce.order_message_actor(subject,target_order,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
    SELECT jsonb_build_object('base64',replace(encode(d.content,'base64'),E'\n',''))
        INTO result FROM commerce.order_message_documents d JOIN commerce.order_messages m ON m.id=d.message_id
        WHERE m.order_id=target_order AND m.id=target_message;
    IF result IS NULL THEN RETURN '404'::jsonb; END IF;
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.read_order_document(subject uuid, target_order bigint, target_store bigint, target_message bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.read_order_document(subject uuid, target_order bigint, target_store bigint, target_message bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.read_order_messages(subject uuid, target_order bigint, target_store bigint, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE result jsonb;
BEGIN
    IF commerce.order_message_actor(subject,target_order,target_store) IS NULL THEN RETURN '404'::jsonb; END IF;
    WITH page AS MATERIALIZED (
        SELECT * FROM commerce.order_messages WHERE order_id=target_order
          AND (before_id IS NULL OR id<before_id) ORDER BY id DESC LIMIT 51
    )
    SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(commerce.order_message_json(p::commerce.order_messages) ORDER BY p.id DESC)
        FROM (SELECT * FROM page ORDER BY id DESC LIMIT 50) p),'[]'::jsonb),
        'more',(SELECT count(*)>50 FROM page)) INTO result;
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.read_order_messages(subject uuid, target_order bigint, target_store bigint, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.read_order_messages(subject uuid, target_order bigint, target_store bigint, before_id bigint) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.send_order_audio(subject uuid, target_order bigint, target_store bigint, request_key uuid, media text, content bytea) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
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
REVOKE ALL ON FUNCTION commerce.send_order_audio(subject uuid, target_order bigint, target_store bigint, request_key uuid, media text, content bytea) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.send_order_audio(subject uuid, target_order bigint, target_store bigint, request_key uuid, media text, content bytea) TO scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.send_order_document(subject uuid, target_order bigint, target_store bigint, request_key uuid, content bytea) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; role_name text; existing commerce.order_messages%ROWTYPE; stored bytea; result jsonb;
BEGIN
    IF request_key IS NULL OR request_key='00000000-0000-0000-0000-000000000000'::uuid
       OR content IS NULL OR octet_length(content) NOT BETWEEN 12 AND 1048576 THEN RETURN '400'::jsonb; END IF;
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
CREATE FUNCTION commerce.send_order_message(subject uuid, target_order bigint, target_store bigint, request_key uuid, message text) RETURNS jsonb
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
        IF existing.body<>message THEN RETURN '409'::jsonb; END IF;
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
CREATE FUNCTION commerce.unread_order_messages(subject uuid, target_store bigint, before_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE actor bigint; role_name text; result jsonb;
BEGIN
    IF target_store IS NULL THEN
        SELECT person_id INTO actor FROM identity.identity_links WHERE provider_subject=subject;
        role_name:='customer';
    ELSE
        SELECT m.person_id INTO actor FROM merchants.store_owners so
        JOIN merchants.merchants m ON m.id=so.merchant_id AND m.state='active'
        JOIN identity.identity_links l ON l.person_id=m.person_id
        JOIN identity.store_access_grants g ON g.store_id=so.store_id AND g.person_id=m.person_id AND g.revoked_at IS NULL
        WHERE so.store_id=target_store AND l.provider_subject=subject
        FOR SHARE OF so,m,l,g;
        role_name:='merchant';
    END IF;
    IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
    WITH unread AS (
        SELECT o.id AS order_id,max(m.id) AS latest_id,count(*) AS unread_count
        FROM commerce.orders o JOIN commerce.order_messages m ON m.order_id=o.id AND m.sender_role<>role_name
        LEFT JOIN commerce.order_message_reads r ON r.order_id=o.id AND r.reader_id=actor AND r.reader_role=role_name
        WHERE ((target_store IS NULL AND o.customer_person_id=actor) OR (target_store IS NOT NULL AND o.store_id=target_store))
          AND (r.through_id IS NULL OR m.id>r.through_id)
        GROUP BY o.id
    ), page AS MATERIALIZED (
        SELECT * FROM unread WHERE before_id IS NULL OR latest_id<before_id ORDER BY latest_id DESC LIMIT 21
    )
    SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(jsonb_build_object(
        'orderId',p.order_id,'latestId',p.latest_id,'count',p.unread_count) ORDER BY p.latest_id DESC)
        FROM (SELECT * FROM page ORDER BY latest_id DESC LIMIT 20) p),'[]'::jsonb),
        'more',(SELECT count(*)>20 FROM page)) INTO result;
    RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.unread_order_messages(subject uuid, target_store bigint, before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.unread_order_messages(subject uuid, target_store bigint, before_id bigint) TO scope_runtime;
