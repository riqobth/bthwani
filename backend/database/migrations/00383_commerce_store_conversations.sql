-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION commerce.store_conversations(subject uuid,target_store bigint,before_id bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; inquiries jsonb; result jsonb;
BEGIN
 actor:=commerce.inquiry_actor(subject,target_store,true);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 inquiries:=commerce.inquiry_inbox(subject,target_store,before_id);
 IF jsonb_typeof(inquiries) IS DISTINCT FROM 'object' THEN RETURN '404'::jsonb; END IF;
 WITH entries AS (
  SELECT e||jsonb_build_object('kind','inquiry') AS value,(e->>'latestId')::bigint AS latest
  FROM jsonb_array_elements(inquiries->'items') e
  UNION ALL
  SELECT jsonb_build_object('kind','order','id',o.id,'latestId',m.id,'body',m.body,'sentAt',m.sent_at,
   'unread',EXISTS(SELECT FROM commerce.order_messages unseen WHERE unseen.order_id=o.id
    AND unseen.sender_role='customer' AND unseen.id>coalesce(r.through_id,0))),m.id
  FROM commerce.orders o
  JOIN LATERAL (SELECT id,body,sent_at FROM commerce.order_messages
   WHERE order_id=o.id ORDER BY id DESC LIMIT 1) m ON before_id IS NULL OR m.id<before_id
  LEFT JOIN commerce.order_message_reads r ON r.order_id=o.id AND r.reader_id=actor AND r.reader_role='merchant'
  WHERE o.store_id=target_store
 ), page AS MATERIALIZED (SELECT * FROM entries ORDER BY latest DESC LIMIT 51)
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(value ORDER BY latest DESC)
  FROM (SELECT * FROM page ORDER BY latest DESC LIMIT 50) p),'[]'::jsonb),
  'more',(SELECT count(*)>50 FROM page) OR coalesce((inquiries->>'more')::boolean,false)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION commerce.store_conversations(subject uuid,target_store bigint,before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION commerce.store_conversations(subject uuid,target_store bigint,before_id bigint) TO scope_runtime;
