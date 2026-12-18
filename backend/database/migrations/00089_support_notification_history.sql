-- +goose Up
CREATE INDEX support_notification_history_idx ON support.notifications(customer_id,id DESC);
-- +goose StatementBegin
CREATE FUNCTION support.notification_history(subject uuid,before_id bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE v_actor bigint; result jsonb;
BEGIN
 v_actor:=support.actor(subject,false);
 IF v_actor IS NULL THEN RETURN '404'::jsonb; END IF;
 WITH page AS MATERIALIZED (
  SELECT * FROM support.notifications WHERE customer_id=v_actor
  AND (before_id IS NULL OR id<before_id) ORDER BY id DESC LIMIT 51
 )
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(jsonb_build_object(
 'id',id,'caseId',case_id,'kind',kind,'createdAt',created_at,'read',read_at IS NOT NULL) ORDER BY id DESC)
 FROM (SELECT * FROM page ORDER BY id DESC LIMIT 50) p),'[]'::jsonb),
 'more',(SELECT count(*)>50 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
REVOKE ALL ON FUNCTION support.notification_history(uuid,bigint) FROM PUBLIC,scope_runtime;
GRANT EXECUTE ON FUNCTION support.notification_history(uuid,bigint) TO scope_runtime;
