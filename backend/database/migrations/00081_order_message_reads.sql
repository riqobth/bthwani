-- +goose Up
CREATE TABLE commerce.order_message_reads (
    order_id bigint NOT NULL REFERENCES commerce.orders(id),
    reader_id bigint NOT NULL REFERENCES identity.people(id),
    reader_role text NOT NULL CHECK (reader_role IN ('customer','merchant')),
    through_id bigint NOT NULL REFERENCES commerce.order_messages(id),
    PRIMARY KEY (order_id,reader_id,reader_role)
);
REVOKE ALL ON commerce.order_message_reads FROM PUBLIC,scope_runtime;

-- +goose StatementBegin
CREATE FUNCTION commerce.mark_order_messages_read(subject uuid,target_order bigint,target_store bigint,through_message bigint)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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

-- +goose StatementBegin
CREATE FUNCTION commerce.unread_order_messages(subject uuid,target_store bigint,before_id bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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

REVOKE ALL ON FUNCTION commerce.mark_order_messages_read(uuid,bigint,bigint,bigint),
    commerce.unread_order_messages(uuid,bigint,bigint) FROM PUBLIC,scope_runtime;
GRANT EXECUTE ON FUNCTION commerce.mark_order_messages_read(uuid,bigint,bigint,bigint),
    commerce.unread_order_messages(uuid,bigint,bigint) TO scope_runtime;
