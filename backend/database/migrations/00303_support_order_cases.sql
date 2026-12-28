-- +goose Up
DROP FUNCTION support.list_cases(subject uuid,as_operator boolean,before_id bigint);

-- +goose StatementBegin
CREATE FUNCTION support.customer_cases(subject uuid,before_id bigint,target_order bigint) RETURNS jsonb
 LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE actor bigint; result jsonb;
BEGIN
 actor:=support.actor(subject,false);
 IF actor IS NULL THEN RETURN '404'::jsonb; END IF;
 IF target_order IS NOT NULL THEN
  IF target_order NOT BETWEEN 1 AND 9007199254740991 THEN RETURN '400'::jsonb; END IF;
  IF NOT EXISTS(SELECT FROM commerce.orders WHERE id=target_order AND customer_person_id=actor)
  THEN RETURN '404'::jsonb; END IF;
 END IF;
 WITH activity AS (
  SELECT m.case_id,max(m.id) AS latest FROM support.messages m
  JOIN support.cases c ON c.id=m.case_id
  WHERE c.customer_id=actor AND (target_order IS NULL OR c.order_id=target_order)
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
REVOKE ALL ON FUNCTION support.customer_cases(subject uuid,before_id bigint,target_order bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION support.customer_cases(subject uuid,before_id bigint,target_order bigint) TO scope_runtime;
