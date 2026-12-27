-- +goose Up
SET LOCAL check_function_bodies = off;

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
