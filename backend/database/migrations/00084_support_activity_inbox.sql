-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION support.case_json(c support.cases) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('id',c.id,'orderId',c.order_id,'subject',c.subject,'state',c.state,
 'createdAt',c.created_at,'latestMessageId',(SELECT max(m.id) FROM support.messages m WHERE m.case_id=c.id));
$$;
-- +goose StatementEnd
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION support.list_cases(subject uuid, as_operator boolean, before_id bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE v_actor bigint; result jsonb;
BEGIN
 v_actor:=support.actor(subject,as_operator);
 IF v_actor IS NULL THEN RETURN '404'::jsonb; END IF;
 WITH activity AS (
  SELECT m.case_id,max(m.id) AS latest FROM support.messages m
  JOIN support.cases c ON c.id=m.case_id
  WHERE as_operator OR c.customer_id=v_actor GROUP BY m.case_id
 ), page AS MATERIALIZED (
  SELECT c AS item,a.latest FROM activity a JOIN support.cases c ON c.id=a.case_id
  WHERE before_id IS NULL OR a.latest<before_id ORDER BY a.latest DESC LIMIT 51
 )
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(support.case_json(p.item) ORDER BY p.latest DESC)
 FROM (SELECT * FROM page ORDER BY latest DESC LIMIT 50) p),'[]'::jsonb),'more',(SELECT count(*)>50 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
