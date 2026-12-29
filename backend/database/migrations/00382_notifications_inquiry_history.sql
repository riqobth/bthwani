-- +goose Up
-- +goose StatementBegin
CREATE FUNCTION notifications.inquiry_history(subject uuid,target_store bigint,before_id bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; role_name text; result jsonb;
BEGIN
 IF (target_store IS NOT NULL AND target_store NOT BETWEEN 1 AND 9007199254740991)
  OR (before_id IS NOT NULL AND before_id NOT BETWEEN 1 AND 9007199254740991) THEN RETURN '400'::jsonb; END IF;
 actor:=commerce.inquiry_actor(subject,target_store,target_store IS NOT NULL);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 role_name:=CASE WHEN target_store IS NULL THEN 'customer' ELSE 'merchant' END;
 WITH page AS MATERIALIZED (
  SELECT m.id,i.id AS inquiry_id,i.store_id,m.sent_at,coalesce(r.through_id>=m.id,false) AS is_read
  FROM commerce.order_messages m JOIN commerce.store_inquiries i ON i.id=m.inquiry_id
  LEFT JOIN commerce.inquiry_reads r ON r.inquiry_id=i.id AND r.reader_id=actor AND r.reader_role=role_name
  WHERE (before_id IS NULL OR m.id<before_id) AND m.sender_role<>role_name
   AND ((target_store IS NULL AND i.customer_id=actor AND m.sender_role='merchant')
     OR (target_store IS NOT NULL AND i.store_id=target_store AND m.sender_role='customer'))
  ORDER BY m.id DESC LIMIT 21
 )
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(jsonb_build_object(
   'id',p.id,'storeId',p.store_id,'inquiryId',p.inquiry_id,'sentAt',p.sent_at,'read',p.is_read) ORDER BY p.id DESC)
   FROM (SELECT * FROM page ORDER BY id DESC LIMIT 20) p),'[]'::jsonb),
   'more',(SELECT count(*)>20 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION notifications.inquiry_history(subject uuid,target_store bigint,before_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION notifications.inquiry_history(subject uuid,target_store bigint,before_id bigint) TO scope_runtime;
