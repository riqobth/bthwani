-- +goose Up
CREATE TABLE commerce.order_messages (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id bigint NOT NULL REFERENCES commerce.orders(id),
    sender_id bigint NOT NULL REFERENCES identity.people(id),
    sender_role text NOT NULL CHECK (sender_role IN ('customer','merchant')),
    request_id uuid NOT NULL,
    body text NOT NULL CHECK (char_length(body) BETWEEN 1 AND 1000 AND body=btrim(body)
        AND body !~ '[[:cntrl:]]'),
    sent_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    UNIQUE (order_id,sender_id,sender_role,request_id)
);
CREATE INDEX order_messages_page_idx ON commerce.order_messages(order_id,id DESC);
REVOKE ALL ON commerce.order_messages FROM PUBLIC,scope_runtime;
REVOKE ALL ON SEQUENCE commerce.order_messages_id_seq FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.order_message_actor(subject uuid,target_order bigint,target_store bigint)
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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

-- +goose StatementBegin
CREATE FUNCTION commerce.order_message_json(m commerce.order_messages)
RETURNS jsonb LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
    SELECT jsonb_build_object('id',m.id,'role',m.sender_role,'body',m.body,'sentAt',m.sent_at);
$$;
-- +goose StatementEnd

-- +goose StatementBegin
CREATE FUNCTION commerce.read_order_messages(subject uuid,target_order bigint,target_store bigint,before_id bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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

-- +goose StatementBegin
CREATE FUNCTION commerce.send_order_message(subject uuid,target_order bigint,target_store bigint,request_key uuid,message text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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

REVOKE ALL ON FUNCTION commerce.order_message_actor(uuid,bigint,bigint),
    commerce.order_message_json(commerce.order_messages),
    commerce.read_order_messages(uuid,bigint,bigint,bigint),
    commerce.send_order_message(uuid,bigint,bigint,uuid,text) FROM PUBLIC,scope_runtime;
GRANT EXECUTE ON FUNCTION commerce.read_order_messages(uuid,bigint,bigint,bigint),
    commerce.send_order_message(uuid,bigint,bigint,uuid,text) TO scope_runtime;
