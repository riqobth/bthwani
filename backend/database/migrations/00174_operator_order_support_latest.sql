-- +goose Up
-- +goose StatementBegin
CREATE OR REPLACE FUNCTION support.operator_order_queue(subject uuid,before_id bigint,target_order bigint,filter_state text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE v_actor bigint; result jsonb;
BEGIN
 v_actor:=support.actor(subject,true);
 IF v_actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF target_order IS NULL OR target_order<1 OR filter_state IS NULL OR filter_state NOT IN ('all','open','resolved','escalated') THEN RETURN '400'::jsonb; END IF;
 WITH page AS MATERIALIZED (
  SELECT c AS item,m.id AS latest FROM support.cases c
  CROSS JOIN LATERAL (SELECT id FROM support.messages WHERE case_id=c.id ORDER BY id DESC LIMIT 1) m
  WHERE c.order_id=target_order AND (before_id IS NULL OR m.id<before_id) AND
   (filter_state='all' OR c.state=filter_state OR
    (filter_state='escalated' AND c.state='open' AND EXISTS(SELECT 1 FROM support.escalations e WHERE e.case_id=c.id)))
  ORDER BY m.id DESC LIMIT 51
 )
 SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(support.case_json(p.item) ORDER BY p.latest DESC)
 FROM (SELECT * FROM page ORDER BY latest DESC LIMIT 50) p),'[]'::jsonb),'more',(SELECT count(*)>50 FROM page)) INTO result;
 RETURN result;
END;
$$;
-- +goose StatementEnd
