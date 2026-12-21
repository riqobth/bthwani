-- +goose Up
CREATE INDEX support_cases_order_idx ON support.cases(order_id,id);
-- +goose StatementBegin
CREATE FUNCTION support.operator_order_queue(subject uuid,before_id bigint,target_order bigint,filter_state text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE v_actor bigint; result jsonb;
BEGIN
 v_actor:=support.actor(subject,true);
 IF v_actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF target_order IS NULL OR target_order<1 OR filter_state IS NULL OR filter_state NOT IN ('all','open','resolved','escalated') THEN RETURN '400'::jsonb; END IF;
 WITH activity AS (
  SELECT m.case_id,max(m.id) AS latest FROM support.cases c JOIN support.messages m ON m.case_id=c.id
  WHERE c.order_id=target_order AND (filter_state='all' OR c.state=filter_state OR
   (filter_state='escalated' AND c.state='open' AND EXISTS(SELECT 1 FROM support.escalations e WHERE e.case_id=c.id)))
  GROUP BY m.case_id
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
REVOKE ALL ON FUNCTION support.operator_order_queue(uuid,bigint,bigint,text) FROM PUBLIC,scope_runtime;
GRANT EXECUTE ON FUNCTION support.operator_order_queue(uuid,bigint,bigint,text) TO scope_runtime;
